import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/entry.dart';
import '../../data/entry_dao.dart';
import '../../providers/app_state.dart';
import '../../services/cloudflare_service.dart';

enum _Deletion { localOnly, withdraw }

Future<bool> showDeletePieceDialog(BuildContext context, Entry entry) async {
  final backend = CloudflareService.instance;
  final app = context.read<AppState>();
  final decision = await showDialog<_Deletion>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Move piece to the Bin?'),
      content: Text(
        backend.isAuthenticated
            ? 'You can keep an existing publication online or withdraw it.'
            : 'The local piece will move to the Bin. Any public copy will stay online.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, _Deletion.localOnly),
          child: const Text('Move to Bin'),
        ),
        if (backend.isAuthenticated)
          TextButton(
            onPressed: () => Navigator.pop(ctx, _Deletion.withdraw),
            child: const Text('Withdraw and move to Bin'),
          ),
      ],
    ),
  );
  if (decision == null || !context.mounted) return false;
  if (decision == _Deletion.withdraw &&
      !await backend.withdrawPublication(
        entry.id,
        isReply: entry.moodColor == 'reflection',
      )) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not withdraw this publication.')),
      );
    }
    return false;
  }
  if (decision == _Deletion.withdraw) {
    await EntryDao.instance.setPublishedRevision(entry.id, null);
  }
  await app.deleteEntry(entry.id);
  return true;
}
