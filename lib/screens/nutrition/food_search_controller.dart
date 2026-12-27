import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/nutrition/food.dart';
import 'package:workout_notes/models/nutrition/food_lookup.dart';
import 'package:workout_notes/models/nutrition/meal_log.dart';
import 'package:workout_notes/models/nutrition/meal_type.dart';
import 'package:workout_notes/models/nutrition/nutrition_selection.dart';
import 'package:workout_notes/models/nutrition/saved_meal.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/services/nutrition_gateway.dart';
import 'package:workout_notes/utils/date_utils.dart';

/// Chip filter shown while the search field is empty.
enum FoodSearchFilter { all, meals, favorites, myFoods }

/// Outcome of resolving a scanned barcode / QR code.
enum BarcodeLookupKind {
  /// Nothing that looks like a product code was scanned.
  invalidCode,

  /// Found in the cache or on Open Food Facts; see [BarcodeLookup.selection].
  found,

  /// The cache had the food but without any variant to select.
  cachedWithoutVariant,

  /// The gateway failed; see [BarcodeLookup.errorCode].
  gatewayError,

  /// The gateway answered without a usable product.
  notFound,
}

class BarcodeLookup {
  const BarcodeLookup(this.kind, {this.selection, this.errorCode});

  final BarcodeLookupKind kind;
  final NutritionSelection? selection;
  final String? errorCode;
}

/// The lists shown before the user types anything, already de-duplicated so a
/// food appears only in the first section that would list it.
class EmptyQuerySections {
  const EmptyQuerySections({
    this.favorites = const [],
    this.mealSuggestions = const [],
    this.recents = const [],
    this.allFoods = const [],
    this.savedMeals,
  });

  final List<FoodWithDetails> favorites;
  final List<FoodWithDetails> mealSuggestions;
  final List<FoodWithDetails> recents;
  final List<FoodWithDetails> allFoods;

  /// Null when the saved-meals tab is hidden.
  final List<SavedMealWithItems>? savedMeals;

  bool get hasSuggestions =>
      favorites.isNotEmpty ||
      mealSuggestions.isNotEmpty ||
      recents.isNotEmpty ||
      allFoods.isNotEmpty ||
      (savedMeals?.isNotEmpty ?? false);
}

/// State and data flow of the food search screen: local (debounced) and remote
/// (explicit, rate limited) search, the suggestion lists, favorites, saved
/// meals and barcode lookup. The screen owns the text field and feeds the
/// controller through [onQueryChanged].
class FoodSearchController extends ChangeNotifier {
  FoodSearchController({
    required this.gateway,
    required this.repository,
    String? mealType,
    String? mealName,
    String? date,
  }) : _selectedMealType = mealType,
       _selectedMealName = mealName,
       date = date ?? dateKey(DateTime.now());

  final NutritionGateway gateway;
  final NutritionRepository repository;

  /// Day (yyyy-MM-dd) that saved meals are logged into.
  final String date;

  /// Remote searches are explicit (keyboard search action / search icon),
  /// because the Open Food Facts endpoint must not be used as type-ahead.
  /// The minimum interval also protects against repeatedly submitting the
  /// same field faster than the provider's anonymous rate limit.
  static const Duration remoteMinInterval = Duration(seconds: 6);

  Timer? _localSearchDebounce;
  DateTime _lastRemoteSearchAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _remoteRequestGeneration = 0;
  int _localRequestGeneration = 0;
  String _query = '';
  bool _disposed = false;

  List<FoodWithDetails> _localResults = const [];
  List<FoodWithDetails> _remoteResults = const [];
  List<FoodWithDetails> _favorites = const [];
  List<FoodWithDetails> _recents = const [];
  List<FoodWithDetails>? _allFoods;
  List<FoodWithDetails> _mealSuggestions = const [];
  List<MealTypeDefinition> _mealTypes = const [];
  List<SavedMealWithItems>? _savedMeals;
  final _filterLoads = <FoodSearchFilter, Future<void>>{};
  FoodSearchFilter _activeFilter = FoodSearchFilter.all;
  String? _selectedMealType;
  String? _selectedMealName;
  bool _suggestionsLoading = true;
  bool _loadingMeal = false;
  bool _isSearchingRemote = false;
  bool _isLoggingMeal = false;
  NutritionGatewayError? _remoteError;
  bool _showQueryTooShort = false;

  List<FoodWithDetails> get localResults => _localResults;
  List<FoodWithDetails> get remoteResults {
    if (_remoteResults.isEmpty) return const [];
    // A local search can finish after the remote response is cached.
    final keys = {for (final row in _localResults) row.food.dedupKey};
    return _remoteResults.where((row) => keys.add(row.food.dedupKey)).toList();
  }

  List<MealTypeDefinition> get mealTypes => _mealTypes;
  FoodSearchFilter get activeFilter => _activeFilter;
  String? get selectedMealType => _selectedMealType;
  bool get suggestionsLoading => switch (_activeFilter) {
    FoodSearchFilter.all => _suggestionsLoading || _loadingMeal,
    FoodSearchFilter.favorites => _suggestionsLoading,
    _ => _filterLoads.containsKey(_activeFilter),
  };
  bool get isSearchingRemote => _isSearchingRemote;
  bool get isLoggingMeal => _isLoggingMeal;
  NutritionGatewayError? get remoteError => _remoteError;
  bool get showQueryTooShort => _showQueryTooShort;

  /// The trimmed text currently typed in the search field.
  String get query => _query;

  /// The full library and saved recipes are only needed on their own tabs.
  /// Cache even empty lists and share in-flight reads across quick tab changes.
  Future<void> setFilter(FoodSearchFilter filter) async {
    _activeFilter = filter;
    final needsData = switch (filter) {
      FoodSearchFilter.meals => _savedMeals == null,
      FoodSearchFilter.myFoods => _allFoods == null,
      _ => false,
    };
    final pending = needsData
        ? _filterLoads.putIfAbsent(filter, () => _loadFilter(filter))
        : null;
    _notify();
    if (pending != null) await pending;
  }

  Future<void> _loadFilter(FoodSearchFilter filter) async {
    try {
      if (filter == FoodSearchFilter.meals) {
        _savedMeals = await repository.getSavedMeals();
      } else {
        _allFoods = await repository.getAllFoods();
      }
    } catch (error) {
      debugPrint('Failed to load $filter: $error');
    } finally {
      unawaited(_filterLoads.remove(filter));
      if (_activeFilter == filter) _notify();
    }
  }

  Future<void> loadSuggestions() async {
    if (_disposed) return;
    final meal = _selectedMealType;
    try {
      final (favorites, recents, types, suggestions) = await (
        repository.getFavoriteFoods(),
        repository.getRecentFoods(),
        repository.getMealTypes(),
        meal == null
            ? Future.value(const <FoodWithDetails>[])
            : repository.getMealSuggestions(meal),
      ).wait;
      if (_disposed) return;
      _favorites = favorites;
      _recents = recents;
      _mealTypes = types;
      if (meal == _selectedMealType) _mealSuggestions = suggestions;
    } catch (error) {
      debugPrint('Failed to load food suggestions: $error');
    } finally {
      _suggestionsLoading = false;
      _notify();
    }
  }

  /// Sections for the empty-query state under the active filter.
  EmptyQuerySections get emptyQuerySections {
    switch (_activeFilter) {
      case FoodSearchFilter.meals:
        return EmptyQuerySections(savedMeals: _savedMeals ?? const []);
      case FoodSearchFilter.myFoods:
        return EmptyQuerySections(allFoods: _allFoods ?? const []);
      case FoodSearchFilter.favorites:
        return EmptyQuerySections(favorites: _favorites);
      case FoodSearchFilter.all:
        final seen = {for (final entry in _favorites) entry.food.id};
        bool unseen(FoodWithDetails entry) => seen.add(entry.food.id);
        return EmptyQuerySections(
          favorites: _favorites,
          mealSuggestions: _mealSuggestions.where(unseen).toList(),
          recents: _recents.where(unseen).toList(),
        );
    }
  }

  Future<void> toggleFavorite(FoodWithDetails result) async {
    final food = result.food;
    final favorite = !(food.isFavorite ?? false);
    _replaceInLists(food.copyWith(isFavorite: favorite));
    try {
      await repository.setFoodFavorite(food.id, favorite);
    } catch (_) {
      if (!_disposed) _replaceInLists(food);
      return;
    }
    // Only these lists change membership or order when a star changes.
    try {
      _favorites = await repository.getFavoriteFoods();
      if (_activeFilter == FoodSearchFilter.myFoods) {
        _allFoods = await repository.getAllFoods();
      } else {
        _allFoods = null;
      }
    } catch (error) {
      debugPrint('Failed to refresh favorites: $error');
    }
    _notify();
  }

  void _replaceInLists(Food food) {
    List<FoodWithDetails> replace(List<FoodWithDetails> items) => [
      for (final row in items)
        if (row.food.id == food.id) row.withFood(food) else row,
    ];
    _localResults = replace(_localResults);
    _favorites = replace(_favorites);
    _recents = replace(_recents);
    if (_allFoods != null) _allFoods = replace(_allFoods!);
    _mealSuggestions = replace(_mealSuggestions);
    _notify();
  }

  // ------------------------------------------------------------------
  // Search
  // ------------------------------------------------------------------

  /// Called on every change of the search field with its current text.
  void onQueryChanged(String value) {
    final term = value.trim();
    if (_query == term) return;
    _query = term;
    _remoteRequestGeneration++;
    _localRequestGeneration++;
    _localSearchDebounce?.cancel();
    _localResults = const [];
    _remoteResults = const [];
    _remoteError = null;
    _isSearchingRemote = false;
    if (query.isNotEmpty) _activeFilter = FoodSearchFilter.all;
    _showQueryTooShort = query.length == 1;
    if (query.length >= 2) {
      _localSearchDebounce = Timer(
        const Duration(milliseconds: 250),
        () => _searchLocal(term),
      );
    }
    _notify();
  }

  Future<void> _searchLocal(String term) async {
    final request = ++_localRequestGeneration;
    List<FoodWithDetails> results;
    try {
      results = await repository.searchLocalFoods(term);
    } catch (_) {
      results = const [];
    }
    if (_disposed || request != _localRequestGeneration) return;
    _localResults = results;
    _notify();
  }

  Future<void> searchRemote(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.length < 2 || _isSearchingRemote) {
      if (query.isNotEmpty && query.length < 2 && !_disposed) {
        _showQueryTooShort = true;
        _notify();
      }
      return;
    }

    final generation = ++_remoteRequestGeneration;
    _isSearchingRemote = true;
    _remoteError = null;
    _showQueryTooShort = false;
    _notify();

    final elapsed = DateTime.now().difference(_lastRemoteSearchAt);
    if (elapsed < remoteMinInterval) {
      await Future<void>.delayed(remoteMinInterval - elapsed);
    }

    if (!_isCurrentRemoteRequest(generation, query)) return;
    _lastRemoteSearchAt = DateTime.now();
    final result = await gateway.search(query);
    if (!_isCurrentRemoteRequest(generation, query)) return;
    if (result.error != null) {
      _remoteResults = const [];
      _remoteError = result.error;
      _isSearchingRemote = false;
      _notify();
      return;
    }
    final hydrated = await _hydrateRemote(result.data ?? const []);
    if (hydrated.isNotEmpty && !_disposed) {
      // Writes can finish while the user is switching back to a filter.
      _allFoods = null;
      _savedMeals = null;
      if (_activeFilter == FoodSearchFilter.myFoods ||
          _activeFilter == FoodSearchFilter.meals) {
        await setFilter(_activeFilter);
      }
    }
    if (!_isCurrentRemoteRequest(generation, query)) return;
    _remoteResults = hydrated;
    _isSearchingRemote = false;
    _remoteError = null;
    _notify();
    if (hydrated.isNotEmpty) {
      _localSearchDebounce?.cancel();
      await _searchLocal(query);
    }
  }

  bool _isCurrentRemoteRequest(int generation, String query) {
    return !_disposed &&
        generation == _remoteRequestGeneration &&
        _query == query;
  }

  Future<FoodWithDetails> _cache(FoodWithDetails details) async {
    final saved = await repository.upsertFoodWithDetails(
      food: details.food,
      variants: details.variants,
      servings: details.servings,
    );
    return details.withFood(saved);
  }

  Future<List<FoodWithDetails>> _hydrateRemote(
    List<FoodWithDetails> results,
  ) async {
    final hydrated = <FoodWithDetails>[];
    for (final result in results) {
      if (result.variants.isEmpty) continue;
      try {
        hydrated.add(await _cache(result));
      } catch (error) {
        debugPrint('Failed to cache a food search result: $error');
      }
    }
    return hydrated;
  }

  // ------------------------------------------------------------------
  // Meal target
  // ------------------------------------------------------------------

  String mealLabel(AppLocalizations loc) {
    final name = _selectedMealName;
    if (name != null && name.trim().isNotEmpty) return name;
    switch (_selectedMealType) {
      case MealType.breakfast:
        return loc.nutritionMealBreakfast;
      case MealType.lunch:
        return loc.nutritionMealLunch;
      case MealType.dinner:
        return loc.nutritionMealDinner;
      case MealType.snacks:
        return loc.nutritionMealSnacks;
    }
    return _selectedMealType ?? '';
  }

  /// Switches the meal the search adds to and reloads its suggestions.
  Future<void> selectMeal(MealTypeDefinition definition, String name) async {
    final mealType = definition.key;
    _selectedMealType = mealType;
    _selectedMealName = name;
    _mealSuggestions = const [];
    _loadingMeal = true;
    _notify();
    try {
      final suggestions = await repository.getMealSuggestions(mealType);
      if (_selectedMealType == mealType) _mealSuggestions = suggestions;
    } catch (error) {
      debugPrint('Failed to load meal suggestions: $error');
    } finally {
      if (_selectedMealType == mealType) {
        _loadingMeal = false;
        _notify();
      }
    }
  }

  /// [selection] tagged with the meal the search is bound to.
  NutritionSelection withSelectedMeal(NutritionSelection selection) {
    return NutritionSelection(
      food: selection.food,
      primaryVariant: selection.primaryVariant,
      servings: selection.servings,
      mealType: _selectedMealType,
      mealName: _selectedMealName,
    );
  }

  // ------------------------------------------------------------------
  // Selections and lookups
  // ------------------------------------------------------------------

  /// Selection for a food the user just created by hand, or null when it has
  /// no variant to log.
  Future<NutritionSelection?> selectionForCreatedFood(Food created) async {
    final details = await repository.getFoodWithDetails(created.id);
    if (details == null || details.variants.isEmpty) return null;
    return NutritionSelection.fromDetails(details);
  }

  /// Resolves a scan: local cache first (no network for known products), then
  /// Open Food Facts by barcode, caching what it finds.
  Future<BarcodeLookup> lookupScannedCode(String rawCode) async {
    final code = extractProductCode(rawCode);
    if (code == null) {
      return const BarcodeLookup(BarcodeLookupKind.invalidCode);
    }
    final local = await repository.getFoodByBarcode(code);
    if (local != null) {
      if (local.variants.isEmpty) {
        return const BarcodeLookup(BarcodeLookupKind.cachedWithoutVariant);
      }
      return BarcodeLookup(
        BarcodeLookupKind.found,
        selection: NutritionSelection.fromDetails(local),
      );
    }
    final result = await gateway.lookupBarcode(code);
    if (result.error != null) {
      return BarcodeLookup(
        BarcodeLookupKind.gatewayError,
        errorCode: result.error!.code,
      );
    }
    final remote = result.data;
    if (remote == null || remote.variants.isEmpty) {
      return const BarcodeLookup(BarcodeLookupKind.notFound);
    }
    FoodWithDetails details;
    try {
      details = await _cache(remote);
    } catch (error) {
      debugPrint('Caching the scanned food failed: $error');
      details = remote;
    }
    return BarcodeLookup(
      BarcodeLookupKind.found,
      selection: NutritionSelection.fromDetails(details),
    );
  }

  /// Extracts a product code from a raw scan. Handles plain barcodes
  /// and QR codes that encode an Open Food Facts product URL.
  static String? extractProductCode(String raw) {
    final trimmed = raw.trim();
    final urlMatch = RegExp(r'/product/(\d+)(?:[/?]|$)').firstMatch(trimmed);
    if (urlMatch != null) return urlMatch.group(1);
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    return digits.isEmpty ? null : digits;
  }

  /// Logs [meal] into [date] under the given meal section. Marks the
  /// controller as logging while the write runs.
  Future<({int added, int skipped})> logSavedMeal(
    SavedMealWithItems meal, {
    required String mealType,
    required String mealName,
  }) async {
    _isLoggingMeal = true;
    _notify();
    try {
      return await repository.addSavedMealToDate(
        date: date,
        mealType: mealType,
        mealName: mealName,
        savedMealId: meal.meal.id,
      );
    } finally {
      if (!_disposed) {
        _isLoggingMeal = false;
        _notify();
      }
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _localSearchDebounce?.cancel();
    super.dispose();
  }
}
