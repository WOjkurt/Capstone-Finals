import 'package:flutter/material.dart';
import '../../injection.dart';
import '../../models/document_models.dart';
import '../../repositories/document_repository.dart';
import '../../theme/app_theme.dart';
import '../../utils/error_handler.dart';
import '../../utils/formatters.dart';

/// What this student has been given, and what they are still waiting for.
///
/// The counter's question is "has this student's TOR gone out yet", so outstanding requests sit at
/// the top and history is collapsed behind a toggle. Printing a document records its own release
/// from the print dialogs, so most rows here appear without anybody typing them; this card is for
/// the other case -- somebody asks for a document today and collects it on Thursday.
class DocumentsCard extends StatefulWidget {
  final String userId;
  final DocumentRepository? repository;

  const DocumentsCard({super.key, required this.userId, this.repository});

  @override
  State<DocumentsCard> createState() => _DocumentsCardState();
}

class _DocumentsCardState extends State<DocumentsCard> {
  late final DocumentRepository _repo = widget.repository ?? getIt<DocumentRepository>();
  List<DocumentRequest>? _rows;
  String? _error;
  bool _busy = false;
  bool _showHistory = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await _repo.forStudent(widget.userId);
      if (mounted) {
        setState(() {
          _rows = rows;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : e.toString());
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e is ApiException ? e.message : e.toString()),
          backgroundColor: AppColors.error,
        ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final result = await showDialog<_NewRequest>(
      context: context,
      builder: (_) => _RecordRequestDialog(repository: _repo),
    );
    if (result == null) return;
    await _run(() => _repo.record(
          widget.userId,
          documentKind: result.kind,
          requestedBy: result.requestedBy,
          purpose: result.purpose,
          copies: result.copies,
          note: result.note,
          releaseNow: result.releaseNow,
        ));
  }

  Future<void> _release(DocumentRequest r) async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _ReleaseDialog(label: r.documentLabel),
    );
    if (note == null) return;
    await _run(() => _repo.release(r.requestId, note: note.isEmpty ? null : note));
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final waiting = rows?.where((r) => !r.isReleased).toList() ?? const <DocumentRequest>[];
    final released = rows?.where((r) => r.isReleased).toList() ?? const <DocumentRequest>[];

    return Container(
      key: const ValueKey('documents_card'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: waiting.isEmpty ? AppColors.border : const Color(0xFFFDE68A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(waiting.isEmpty ? Icons.description_outlined : Icons.pending_outlined,
                  size: 18, color: waiting.isEmpty ? AppColors.textSecondary : const Color(0xFFB45309)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  rows == null
                      ? (_error ?? 'Loading documents…')
                      : waiting.isEmpty
                          ? (released.isEmpty
                              ? 'No documents requested yet'
                              : 'Documents: nothing outstanding')
                          : '${waiting.length} document${waiting.length == 1 ? '' : 's'} not yet released',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _error != null && rows == null ? AppColors.error : AppColors.textPrimary,
                  ),
                ),
              ),
              OutlinedButton.icon(
                key: const ValueKey('record_document_button'),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Record request'),
                onPressed: _busy || rows == null ? null : _add,
              ),
            ],
          ),
          for (final r in waiting)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                key: ValueKey('document_${r.requestId}'),
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.documentLabel + (r.copies > 1 ? ' × ${r.copies}' : ''),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        Text(
                          [
                            if (r.recordedAt != null) 'Asked ${formatDate(r.recordedAt!)}',
                            if (r.requestedBy != null) 'by ${r.requestedBy}',
                            if (r.purpose != null) 'for ${r.purpose}',
                          ].join(' '),
                          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                        ),
                        if (r.note != null)
                          Text(r.note!, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                  TextButton(
                    key: ValueKey('release_document_${r.requestId}'),
                    onPressed: _busy ? null : () => _release(r),
                    child: const Text('Mark released'),
                  ),
                ],
              ),
            ),
          if (released.isNotEmpty) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('show_document_history'),
                onPressed: () => setState(() => _showHistory = !_showHistory),
                child: Text(_showHistory ? 'Hide released documents' : 'Show released documents (${released.length})'),
              ),
            ),
            if (_showHistory)
              for (final r in released)
                Padding(
                  key: ValueKey('released_document_${r.requestId}'),
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '${r.documentLabel}${r.copies > 1 ? ' × ${r.copies}' : ''}. Released'
                    '${r.releasedAt != null ? ' ${formatDate(r.releasedAt!)}' : ''}'
                    '${r.releasedByName != null ? ' by ${r.releasedByName}' : ''}'
                    '${r.releaseNote != null ? ' (${r.releaseNote})' : ''}',
                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

class _NewRequest {
  final String kind;
  final String? requestedBy;
  final String? purpose;
  final int copies;
  final String? note;
  final bool releaseNow;

  const _NewRequest({
    required this.kind,
    this.requestedBy,
    this.purpose,
    required this.copies,
    this.note,
    required this.releaseNow,
  });
}

/// Taking a request down. "Already handed over" is here because at the counter the request and
/// the release are usually the same moment, and making that two entries is how a log dies.
class _RecordRequestDialog extends StatefulWidget {
  final DocumentRepository repository;

  const _RecordRequestDialog({required this.repository});

  @override
  State<_RecordRequestDialog> createState() => _RecordRequestDialogState();
}

class _RecordRequestDialogState extends State<_RecordRequestDialog> {
  final _requestedBy = TextEditingController();
  final _purpose = TextEditingController();
  final _note = TextEditingController();
  List<DocumentKindOption>? _kinds;
  String? _kind;
  int _copies = 1;
  bool _releaseNow = true;

  @override
  void initState() {
    super.initState();
    _loadKinds();
  }

  Future<void> _loadKinds() async {
    try {
      final kinds = await widget.repository.kinds();
      if (mounted) {
        setState(() {
          _kinds = kinds;
          _kind ??= kinds.isEmpty ? null : kinds.first.kind;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _kinds = const []);
    }
  }

  @override
  void dispose() {
    _requestedBy.dispose();
    _purpose.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kinds = _kinds;
    return AlertDialog(
      key: const ValueKey('record_request_dialog'),
      title: const Text('Record a document request'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (kinds == null)
                const Padding(padding: EdgeInsets.all(8), child: Text('Loading documents…'))
              else
                DropdownButtonFormField<String>(
                  key: const ValueKey('document_kind_field'),
                  initialValue: _kind,
                  decoration: const InputDecoration(labelText: 'Document'),
                  items: [
                    for (final k in kinds) DropdownMenuItem(value: k.kind, child: Text(k.label)),
                  ],
                  onChanged: (v) => setState(() => _kind = v),
                ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('requested_by_field'),
                controller: _requestedBy,
                decoration: const InputDecoration(
                  labelText: 'Asked by (optional)',
                  hintText: 'e.g. the student, the mother, USC registrar',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('purpose_field'),
                controller: _purpose,
                decoration: const InputDecoration(
                  labelText: 'Purpose (optional)',
                  hintText: 'e.g. for employment, for transfer to USC',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('Copies', style: TextStyle(fontSize: 13)),
                  const SizedBox(width: 12),
                  IconButton(
                    key: const ValueKey('fewer_copies'),
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: _copies > 1 ? () => setState(() => _copies--) : null,
                  ),
                  Text('$_copies', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  IconButton(
                    key: const ValueKey('more_copies'),
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: _copies < 20 ? () => setState(() => _copies++) : null,
                  ),
                ],
              ),
              TextField(
                key: const ValueKey('note_field'),
                controller: _note,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
              ),
              const SizedBox(height: 4),
              CheckboxListTile(
                key: const ValueKey('release_now_checkbox'),
                value: _releaseNow,
                onChanged: (v) => setState(() => _releaseNow = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Already handed over', style: TextStyle(fontSize: 13)),
                subtitle: const Text('Leave unticked if they are collecting it later',
                    style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('save_request_button'),
          onPressed: _kind == null
              ? null
              : () => Navigator.pop(
                    context,
                    _NewRequest(
                      kind: _kind!,
                      requestedBy: _blankToNull(_requestedBy.text),
                      purpose: _blankToNull(_purpose.text),
                      copies: _copies,
                      note: _blankToNull(_note.text),
                      releaseNow: _releaseNow,
                    ),
                  ),
          child: const Text('Save'),
        ),
      ],
    );
  }

  static String? _blankToNull(String s) => s.trim().isEmpty ? null : s.trim();
}

class _ReleaseDialog extends StatefulWidget {
  final String label;

  const _ReleaseDialog({required this.label});

  @override
  State<_ReleaseDialog> createState() => _ReleaseDialogState();
}

class _ReleaseDialogState extends State<_ReleaseDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        key: const ValueKey('release_dialog'),
        title: Text('Mark ${widget.label} as released?'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'This records the date and your name against the request. It cannot be undone, and '
                'a further copy is recorded as a new request.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('release_note_field'),
                controller: _note,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  hintText: 'e.g. picked up by the mother',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('confirm_release_button'),
            onPressed: () => Navigator.pop(context, _note.text.trim()),
            child: const Text('Mark released'),
          ),
        ],
      );
}
