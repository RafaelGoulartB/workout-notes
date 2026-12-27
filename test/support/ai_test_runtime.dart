import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workout_notes/services/ai_image_attachment_store.dart';
import 'package:workout_notes/state/ai_chat_service.dart';

/// Exercise real file cleanup without depending on an Android platform channel.
AiImageAttachmentStore testImageStore() {
  final root = Directory.systemTemp.createTempSync('wn-chat-');
  final store = _TestImageStore(root);
  addTearDown(() async {
    try {
      await Future.wait(store.cleanups);
    } finally {
      if (root.existsSync()) root.deleteSync(recursive: true);
    }
  });
  return store;
}

// Startup sweeps run in the background. Finish them before removing their
// directory and surface errors even though the app treats them as best effort.
class _TestImageStore extends AiImageAttachmentStore {
  _TestImageStore(Directory root)
    : super(rootDirectoryProvider: () async => root);

  final cleanups = <Future<void>>[];

  @override
  Future<void> deleteOrphans(Set<String> retainedPaths) {
    final cleanup = super.deleteOrphans(retainedPaths);
    cleanups.add(cleanup);
    return cleanup;
  }
}

/// Wait for the service to publish completion, including cancellation or error.
Future<void> waitForChatIdle(AiChatService chat) async {
  if (chat.state.turn == null) return;
  final done = Completer<void>();
  void check() {
    if (!done.isCompleted && chat.state.turn == null) done.complete();
  }

  chat.addListener(check);
  try {
    await done.future;
  } finally {
    chat.removeListener(check);
  }
}
