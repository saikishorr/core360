import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../db/local_store.dart';
import '../entities/entity_types.dart';
import '../providers.dart';
import '../theme/tokens.dart';
import '../utils/formatters.dart';
import '../utils/json.dart';
import '../widgets/markdown_editor.dart';
import '../widgets/widgets.dart';

/// Declarative field description. Values are stored in the record map in server format.
sealed class FieldSpec {
  const FieldSpec(this.key, this.label, {this.required = false, this.hint, this.visibleWhen, this.helper});

  final String key;
  final String label;
  final bool required;
  final String? hint;
  final String? helper;
  final bool Function(Json data)? visibleWhen;
}

class TextSpec extends FieldSpec {
  const TextSpec(super.key, super.label, {super.required, super.hint, super.visibleWhen, super.helper, this.lines = 1, this.maxLength = 500, this.keyboard, this.markdown = false, this.preview});

  final int lines;
  final int maxLength;
  final TextInputType? keyboard;

  /// Shows the Markdown editor with its formatting bar and preview.
  final bool markdown;

  /// Shown below the field while it has text, e.g. the drawing of a diagram.
  final Widget Function(String text)? preview;
}

class MoneySpec extends FieldSpec {
  const MoneySpec(super.key, super.label, {super.required, super.hint, super.visibleWhen, super.helper, this.allowNegative = false, this.allowZero = false});

  final bool allowNegative;
  final bool allowZero;
}

class IntSpec extends FieldSpec {
  const IntSpec(super.key, super.label, {super.required, super.hint, super.visibleWhen, super.helper, this.min, this.max, this.suffix});

  final int? min;
  final int? max;
  final String? suffix;
}

class DecimalSpec extends FieldSpec {
  const DecimalSpec(super.key, super.label, {super.required, super.hint, super.visibleWhen, super.helper, this.suffix});

  final String? suffix;
}

class DateSpec extends FieldSpec {
  const DateSpec(super.key, super.label, {super.required, super.visibleWhen, super.helper});
}

class DateTimeSpec extends FieldSpec {
  const DateTimeSpec(super.key, super.label, {super.required, super.visibleWhen, super.helper});
}

class TimeSpec extends FieldSpec {
  const TimeSpec(super.key, super.label, {super.required, super.visibleWhen, super.helper});
}

class BoolSpec extends FieldSpec {
  const BoolSpec(super.key, super.label, {super.visibleWhen, super.helper});
}

class EnumSpec extends FieldSpec {
  const EnumSpec(super.key, super.label, this.options, {super.required = true, super.visibleWhen, super.helper, this.labels});

  final List<String> options;
  final Map<String, String>? labels;
}

/// Optional visual choice without coupling the form engine to a feature.
class ThumbnailSpec extends FieldSpec {
  const ThumbnailSpec(super.key, super.label, {required this.options, required this.thumbnail});
  final Map<String, String> options;
  final Widget Function(BuildContext context, String key) thumbnail;
}

/// Reference to another record of [type]; [display] renders the option label.
class RefSpec extends FieldSpec {
  const RefSpec(super.key, super.label, this.type, {super.required, super.visibleWhen, super.helper, this.display, this.filter});

  final EntityType type;
  final String Function(Json r)? display;
  final bool Function(Json r, Json form)? filter;
}

class SliderSpec extends FieldSpec {
  const SliderSpec(super.key, super.label, {required this.min, required this.max, super.visibleWhen, super.helper});

  final int min;
  final int max;
}

/// A complete editor for one entity type.
class FormDefinition {
  const FormDefinition({
    required this.title,
    required this.fields,
    this.defaults,
    this.validate,
    this.beforeSave,
    this.prepare,
    this.beforeDelete,
    this.validateStored,
    this.deleteWarning,
  });

  final String title;
  final List<FieldSpec> fields;

  /// Initial values for new records.
  final Json Function()? defaults;

  /// Cross-field validation: returns field -> message.
  final Map<String, String> Function(Json data)? validate;

  /// Last chance to derive values (e.g. UTC intervals) before saving.
  final Json Function(Json data)? beforeSave;

  /// Derives editable helper values after loading (inverse of [beforeSave]).
  final Json Function(Json data)? prepare;

  /// Optional record to save just before deletion (e.g. mark a generated block as user-edited so it is not re-created).
  final Json? Function(Json data)? beforeDelete;

  /// Checks that need other local records (run after [beforeSave], on the record about to be saved): returns field -> message.
  final Future<Map<String, String>> Function(Json toSave, LocalStore store)? validateStored;

  /// A specific warning shown in the delete confirmation (null = the generic message).
  final Future<String?> Function(Json data, LocalStore store)? deleteWarning;
}

String _displayOf(Json r) => r.strOrNull('name') ?? r.strOrNull('title') ?? r.strOrNull('jobTitle') ?? r.strOrNull('roundName') ?? r.str('id');

/// Generic create/edit screen. [id] null = create.
class EntityFormScreen extends ConsumerStatefulWidget {
  const EntityFormScreen({super.key, required this.type, required this.definition, this.id, this.initial = const {}});

  final EntityType type;
  final FormDefinition definition;
  final String? id;
  final Json initial;

  @override
  ConsumerState<EntityFormScreen> createState() => _EntityFormScreenState();
}

class _EntityFormScreenState extends ConsumerState<EntityFormScreen> {
  final _formKey = GlobalKey<FormState>();
  Json? _data;
  Map<String, String> _errors = {};
  bool _saving = false;

  /// Something was entered that is not saved yet.
  bool _changed = false;

  bool get _isNew => widget.id == null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final existing = await ref.read(localStoreProvider).get(widget.type, widget.id);
    final base = existing ?? {...?widget.definition.defaults?.call(), ...widget.initial};
    setState(() => _data = widget.definition.prepare?.call(base) ?? base);
  }

  void _set(String key, Object? value) => setState(() {
    _data![key] = value;
    _changed = true;
    _errors.remove(key);
  });

  Future<void> _save() async {
    final data = _data!;
    final errors = <String, String>{};
    for (final f in widget.definition.fields) {
      if (f.visibleWhen != null && !f.visibleWhen!(data)) continue;
      final v = data[f.key];
      if (f.required && (v == null || (v is String && v.trim().isEmpty))) errors[f.key] = '${f.label} is required';
    }
    if (!(_formKey.currentState?.validate() ?? true)) errors['_form'] = 'Fix the highlighted fields';
    errors.addAll(widget.definition.validate?.call(data) ?? {});
    if (errors.isNotEmpty) {
      setState(() => _errors = errors);
      return;
    }

    setState(() => _saving = true);
    try {
      final toSave = widget.definition.beforeSave?.call(Json.of(data)) ?? data;
      final store = ref.read(localStoreProvider);
      final stored = await widget.definition.validateStored?.call({...toSave, 'id': ?widget.id}, store) ?? const {};
      if (stored.isNotEmpty) {
        if (mounted) {
          setState(() {
            _saving = false;
            _errors = stored;
          });
        }
        return;
      }
      await store.save(widget.type, toSave);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showSnack(context, 'Could not save: $e', error: true);
      }
      return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _delete() async {
    final store = ref.read(localStoreProvider);
    final warning = _data == null ? null : await widget.definition.deleteWarning?.call(Json.of(_data!), store);
    if (!mounted) return;
    final ok = await confirmDestructive(
      context,
      title: 'Delete ${widget.type.label.toLowerCase()}?',
      message: warning ?? 'This removes it from all your devices after the next sync.',
    );
    if (!ok) return;
    final mark = _data == null ? null : widget.definition.beforeDelete?.call(Json.of(_data!));
    if (mark != null) await store.save(widget.type, mark, runHooks: false);
    await store.remove(widget.type, widget.id!);
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _leave() async {
    if (!await confirmDestructive(context, title: 'Discard your changes?', message: 'What you entered here is not saved.', confirm: 'Discard')) return;
    if (mounted) Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_changed,
        onPopInvokedWithResult: (didPop, _) => didPop ? null : _leave(),
        child: _form(context),
      );

  Widget _form(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'New ${widget.definition.title}' : 'Edit ${widget.definition.title}'),
        actions: [if (!_isNew) IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: _delete)],
      ),
      body: data == null
          ? const SkeletonList(count: 4)
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                children: [
                  for (final f in widget.definition.fields)
                    if (f.visibleWhen == null || f.visibleWhen!(data))
                      Padding(
                        padding: const EdgeInsets.only(bottom: Spacing.md),
                        child: _field(f, data),
                      ),
                ],
              ),
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.lg),
          child: FilledButton(
            onPressed: _saving || data == null ? null : _save,
            child: _saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Save'),
          ),
        ),
      ),
    );
  }

  Widget _textField(TextSpec f, String label, InputDecoration decoration) => TextFormField(
        key: ValueKey(f.key),
        initialValue: _data![f.key] as String? ?? '',
        maxLines: f.lines,
        minLines: 1,
        maxLength: f.lines > 1 ? null : f.maxLength,
        keyboardType: f.keyboard ?? (f.lines > 1 ? TextInputType.multiline : TextInputType.text),
        textCapitalization: TextCapitalization.sentences,
        decoration: decoration.copyWith(counterText: ''),
        onChanged: (v) => _set(f.key, v.trim().isEmpty ? null : v),
        validator: (v) => (v?.length ?? 0) > f.maxLength * (f.lines > 1 ? 40 : 1) ? 'Too long' : null,
      );

  Widget _field(FieldSpec f, Json data) {
    final error = _errors[f.key];
    final label = f.required ? '${f.label} *' : f.label;
    InputDecoration deco({String? suffix, String? prefix}) =>
        InputDecoration(labelText: label, hintText: f.hint, helperText: f.helper, errorText: error, suffixText: suffix, prefixText: prefix);

    switch (f) {
      case TextSpec(markdown: true):
        return MarkdownField(
          key: ValueKey(f.key),
          label: label,
          initialValue: data[f.key] as String? ?? '',
          minLines: f.lines > 8 ? 8 : f.lines,
          compact: f.lines < 8,
          maxLength: f.maxLength,
          hint: f.hint,
          helper: f.helper,
          errorText: error,
          onChanged: (v) => _set(f.key, v.trim().isEmpty ? null : v),
        );
      case TextSpec(preview: final preview?):
        final text = data[f.key] as String? ?? '';
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _textField(f, label, deco()),
          if (text.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: Spacing.sm), child: preview(text)),
        ]);
      case TextSpec():
        return _textField(f, label, deco());
      case MoneySpec():
        return TextFormField(
          key: ValueKey(f.key),
          initialValue: MoneyFmt.toInput(data[f.key] as int?),
          keyboardType: TextInputType.numberWithOptions(decimal: true, signed: f.allowNegative),
          decoration: deco(prefix: '₹ '),
          onChanged: (v) => _set(f.key, MoneyFmt.parse(v)),
          validator: (v) {
            if (v == null || v.trim().isEmpty) return null;
            final minor = MoneyFmt.parse(v);
            if (minor == null) return 'Enter a valid amount (max 2 decimals)';
            if (!f.allowNegative && minor < 0) return 'Amount cannot be negative';
            if (!f.allowZero && minor == 0) return 'Amount must not be zero';
            return null;
          },
        );
      case IntSpec():
        return TextFormField(
          key: ValueKey(f.key),
          initialValue: data[f.key]?.toString() ?? '',
          keyboardType: TextInputType.number,
          decoration: deco(suffix: f.suffix),
          onChanged: (v) => _set(f.key, int.tryParse(v)),
          validator: (v) {
            if (v == null || v.isEmpty) return null;
            final n = int.tryParse(v);
            if (n == null) return 'Enter a whole number';
            if (f.min != null && n < f.min!) return 'Minimum ${f.min}';
            if (f.max != null && n > f.max!) return 'Maximum ${f.max}';
            return null;
          },
        );
      case DecimalSpec():
        return TextFormField(
          key: ValueKey(f.key),
          initialValue: data[f.key]?.toString() ?? '',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: deco(suffix: f.suffix),
          onChanged: (v) => _set(f.key, num.tryParse(v)),
          validator: (v) => v == null || v.isEmpty || num.tryParse(v) != null ? null : 'Enter a number',
        );
      case BoolSpec():
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(f.label),
          subtitle: f.helper == null ? null : Text(f.helper!),
          value: data[f.key] == true,
          onChanged: (v) => _set(f.key, v),
        );
      case SliderSpec():
        final v = (data[f.key] as num?)?.toInt() ?? f.min;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${f.label}: $v', style: Theme.of(context).textTheme.labelLarge),
            Slider(value: v.toDouble(), min: f.min.toDouble(), max: f.max.toDouble(), divisions: f.max - f.min, label: '$v', onChanged: (x) => _set(f.key, x.round())),
          ],
        );
      case EnumSpec():
        return DropdownButtonFormField<String>(
          key: ValueKey(f.key),
          initialValue: f.options.contains(data[f.key]) ? data[f.key] as String : null,
          decoration: deco(),
          isExpanded: true,
          items: [
            if (!f.required) const DropdownMenuItem<String>(child: Text('—')),
            for (final o in f.options) DropdownMenuItem(value: o, child: Text(f.labels?[o] ?? o.humanized)),
          ],
          onChanged: (v) => _set(f.key, v),
        );
      case ThumbnailSpec():
        final value = data[f.key] as String?;
        return ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(f.label),
          subtitle: Text(f.options[value] ?? 'Default muscle icon'),
          leading: value == null ? const Icon(Icons.accessibility_new) : f.thumbnail(context, value),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () async {
            final result = await showModalBottomSheet<String>(
              context: context,
              isScrollControlled: true,
              builder: (c) => SafeArea(
                child: SizedBox(
                  height: MediaQuery.sizeOf(c).height * 0.75,
                  child: Column(
                    children: [
                      ListTile(
                        title: Text(f.label),
                        trailing: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(c)),
                      ),
                      TextButton(onPressed: () => Navigator.pop(c, ''), child: const Text('Use default muscle icon')),
                      Expanded(
                        child: GridView.count(
                          crossAxisCount: 2,
                          childAspectRatio: 1.35,
                          children: [
                            for (final entry in f.options.entries)
                              InkWell(
                                onTap: () => Navigator.pop(c, entry.key),
                                child: Padding(
                                  padding: const EdgeInsets.all(Spacing.sm),
                                  child: Column(
                                    children: [
                                      Expanded(child: f.thumbnail(c, entry.key)),
                                      Text(entry.value, textAlign: TextAlign.center),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
            if (result != null && mounted) _set(f.key, result.isEmpty ? null : result);
          },
        );
      case RefSpec():
        return _RefField(spec: f, data: data, decoration: deco(), onChanged: (v) => _set(f.key, v));
      case DateSpec():
        final d = data.date(f.key);
        return _PickerField(
          decoration: deco().copyWith(suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)),
          text: d == null ? '' : DateFmt.date(d),
          onClear: f.required ? null : () => _set(f.key, null),
          onTap: () async {
            final picked = await showDatePicker(context: context, initialDate: d ?? AppTime.today(), firstDate: DateTime(1970), lastDate: DateTime(2100));
            if (picked != null) _set(f.key, AppTime.isoDate(picked));
          },
        );
      case DateTimeSpec():
        final utc = data.utc(f.key);
        final local = utc == null ? null : AppTime.local(utc);
        return _PickerField(
          decoration: deco().copyWith(suffixIcon: const Icon(Icons.schedule, size: 18)),
          text: local == null ? '' : DateFmt.dateTime(local),
          onClear: f.required ? null : () => _set(f.key, null),
          onTap: () async {
            final base = local ?? AppTime.now();
            final date = await showDatePicker(context: context, initialDate: base, firstDate: DateTime(1970), lastDate: DateTime(2100));
            if (date == null || !mounted) return;
            final time = await showTimePicker(
              context: context,
              initialTime: TimeOfDay(hour: base.hour, minute: base.minute),
            );
            if (time == null) return;
            _set(f.key, AppTime.isoUtc(AppTime.toUtc(DateTime(date.year, date.month, date.day, time.hour, time.minute))));
          },
        );
      case TimeSpec():
        final raw = data[f.key] as String?;
        final parts = raw?.split(':');
        final t = parts == null || parts.length < 2 ? null : TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
        return _PickerField(
          decoration: deco().copyWith(suffixIcon: const Icon(Icons.access_time, size: 18)),
          text: t == null ? '' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
          onClear: f.required ? null : () => _set(f.key, null),
          onTap: () async {
            final picked = await showTimePicker(context: context, initialTime: t ?? const TimeOfDay(hour: 9, minute: 0));
            if (picked != null) _set(f.key, AppTime.isoTime(picked.hour, picked.minute));
          },
        );
    }
  }
}

class _PickerField extends StatelessWidget {
  const _PickerField({required this.decoration, required this.text, required this.onTap, this.onClear});

  final InputDecoration decoration;
  final String text;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(Radii.md),
    child: InputDecorator(
      decoration: decoration.copyWith(
        suffixIcon: text.isNotEmpty && onClear != null ? IconButton(tooltip: 'Clear', icon: const Icon(Icons.close, size: 18), onPressed: onClear) : decoration.suffixIcon,
      ),
      isEmpty: text.isEmpty,
      child: Text(text),
    ),
  );
}

class _RefField extends ConsumerWidget {
  const _RefField({required this.spec, required this.data, required this.decoration, required this.onChanged});

  final RefSpec spec;
  final Json data;
  final InputDecoration decoration;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(entityListProvider(spec.type)).value ?? const [];
    final filtered = options.where((r) => r['id'] != data['id'] && (spec.filter?.call(r, data) ?? true)).toList();
    final current = data[spec.key] as String?;
    final valid = filtered.any((r) => r['id'] == current);
    return DropdownButtonFormField<String>(
      key: ValueKey('${spec.key}-${filtered.length}'),
      initialValue: valid ? current : null,
      decoration: decoration,
      isExpanded: true,
      items: [
        if (!spec.required) const DropdownMenuItem<String>(child: Text('—')),
        for (final r in filtered)
          DropdownMenuItem(
            value: r['id'] as String,
            child: Text(spec.display?.call(r) ?? _displayOf(r), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }
}
