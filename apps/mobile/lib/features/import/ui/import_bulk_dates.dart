import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:ourney_core/ourney_core.dart';
import 'package:path/path.dart' as p;

import '../../../ui/ui.dart';
import '../data/import_draft.dart';
import '../data/photo_dates.dart';
import '../l10n/generated/import_localizations.dart';
import 'import_date_sheet.dart';

sealed class ImportDateEdit {
  const ImportDateEdit();
  LocalDate dateFor(DraftPhoto photo);
  void apply(DraftPhoto photo);
}

class AssignImportDate extends ImportDateEdit {
  const AssignImportDate(this.date);
  final LocalDate date;
  @override
  LocalDate dateFor(DraftPhoto photo) => date;
  @override
  void apply(DraftPhoto photo) {
    if (photo.date != date) photo.setDate(date);
  }
}

class ShiftImportDates extends ImportDateEdit {
  const ShiftImportDates(this.days);
  final int days;
  @override
  LocalDate dateFor(DraftPhoto photo) => photo.date!.addDays(days);
  @override
  void apply(DraftPhoto photo) {
    photo.date = dateFor(photo);
    photo.source = PhotoDateSource.manual;
  }
}

class ImportBulkDates extends StatefulWidget {
  const ImportBulkDates({
    required this.photos,
    required this.today,
    required this.undatedOnly,
    super.key,
  });
  final List<DraftPhoto> photos;
  final LocalDate today;
  final bool undatedOnly;
  @override
  State<ImportBulkDates> createState() => _ImportBulkDatesState();
}

class _ImportBulkDatesState extends State<ImportBulkDates> {
  static const first = LocalDate(importMinYear, 1, 1);
  late LocalDate _assigned = widget.photos.first.date ?? widget.today;
  bool _shift = false;
  final _days = TextEditingController(text: '1');
  @override
  void dispose() {
    _days.dispose();
    super.dispose();
  }

  String _fmt(LocalDate date) =>
      DateFormat.yMMMd(Localizations.localeOf(context).toString())
          .format(DateTime(date.year, date.month, date.day));
  Future<void> _chooseDate() async {
    final date = await showImportDateSheet(
      context,
      initial: _assigned,
      first: first,
      last: widget.today,
    );
    if (date != null && mounted) setState(() => _assigned = date);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ImportL10n.of(context);
    final days = int.tryParse(_days.text.trim());
    final missing = widget.photos.where((photo) => photo.date == null).toList();
    String? error;
    ImportDateEdit? edit;
    if (!_shift) {
      edit = AssignImportDate(_assigned);
    } else if (missing.isNotEmpty) {
      error = l10n.import_shiftMissing(
        missing.length,
        missing.take(3).map((photo) => p.basename(photo.path)).join(', '),
      );
    } else if (days == null || days == 0) {
      error = l10n.import_shiftNonzero;
    } else if (widget.photos.any(
      (photo) =>
          days < photo.date!.daysUntil(first) ||
          days > photo.date!.daysUntil(widget.today),
    )) {
      error = l10n.import_shiftBounds(_fmt(first), _fmt(widget.today));
    } else {
      edit = ShiftImportDates(days);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          l10n.import_bulkSetDate(widget.photos.length),
          style: UiText.h2(size: 22, color: context.ui.ink),
        ),
        if (!widget.undatedOnly)
          Wrap(
            spacing: UiSpace.sm,
            children: [
              ChoiceChip(
                key: const ValueKey('import-assign-mode'),
                label: Text(l10n.import_assignDate),
                selected: !_shift,
                onSelected: (_) => setState(() => _shift = false),
              ),
              ChoiceChip(
                key: const ValueKey('import-shift-mode'),
                label: Text(l10n.import_shiftDates),
                selected: _shift,
                onSelected: (_) => setState(() => _shift = true),
              ),
            ],
          ),
        const SizedBox(height: UiSpace.sm),
        if (_shift)
          TextField(
            key: const ValueKey('import-shift-days'),
            controller: _days,
            keyboardType: const TextInputType.numberWithOptions(signed: true),
            decoration: InputDecoration(
              labelText: l10n.import_shiftDaysLabel,
              helperText: l10n.import_shiftDaysHint,
              helperMaxLines: 3,
            ),
            onChanged: (_) => setState(() {}),
          )
        else
          UiButton.secondary(
            key: const ValueKey('import-choose-bulk-date'),
            label: _fmt(_assigned),
            onPressed: _chooseDate,
          ),
        const SizedBox(height: UiSpace.md),
        if (error != null)
          Semantics(liveRegion: true, child: Text(error))
        else if (edit != null) ...[
          Text(l10n.import_previewLabel),
          for (final photo in widget.photos.take(3))
            Text(
              '${photo.date == null ? l10n.import_noDate : _fmt(photo.date!)} → ${_fmt(edit.dateFor(photo))}',
            ),
        ],
        const SizedBox(height: UiSpace.md),
        UiButton(
          key: const ValueKey('import-apply-bulk-date'),
          label: l10n.import_applyDates(widget.photos.length),
          onPressed: edit == null
              ? null
              : () => Navigator.of(context).pop(edit),
        ),
        UiButton.ghost(
          key: const ValueKey('import-cancel-bulk-date'),
          label: l10n.import_dateCancel,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
