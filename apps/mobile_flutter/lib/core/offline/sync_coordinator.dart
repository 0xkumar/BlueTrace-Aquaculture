import '../data/app_repository.dart';
import 'local_command_queue.dart';

class SyncResult {
  const SyncResult({required this.sent, required this.remaining});
  final int sent, remaining;
}

class SyncCoordinator {
  SyncCoordinator(this.repository, {LocalCommandQueue? queue})
    : queue = queue ?? LocalCommandQueue();
  final AppRepository repository;
  final LocalCommandQueue queue;

  Future<SyncResult> flush() async {
    final pending = await queue.read();
    var sent = 0;
    for (final command in pending) {
      try {
        if (command.type == 'SAVE_FEED') {
          final p = command.payload;
          await repository.saveFeed(
            pondId: p['pondId'] as String,
            date: DateTime.parse(p['date'] as String),
            session: (p['session'] as num).toInt(),
            feedProductId: p['feedProductId'] as String,
            quantityKg: (p['quantityKg'] as num).toDouble(),
            idempotencyKey: p['idempotencyKey'] as String,
          );
        } else if (command.type == 'DELETE_FEED') {
          final p = command.payload;
          await repository.deleteFeed(
            pondId: p['pondId'] as String,
            date: DateTime.parse(p['date'] as String),
            session: (p['session'] as num).toInt(),
          );
        } else {
          continue;
        }
        await queue.remove(command.id);
        sent++;
      } catch (_) {
        // Stop at first network/server failure to preserve ordering and retry later.
        break;
      }
    }
    return SyncResult(sent: sent, remaining: (await queue.read()).length);
  }
}
