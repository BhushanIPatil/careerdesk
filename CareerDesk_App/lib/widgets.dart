import 'package:flutter/material.dart';

import 'api.dart';

const green = Color(0xff1b5e42);
const ink = Color(0xff202124);
const muted = Color(0xff5f6368);
const line = Color(0xffe0e3e7);
const surface = Color(0xfff8f9fa);
const mint = Color(0xffeaf2ed);

ThemeData careerTheme() => ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(
    seedColor: green,
    primary: green,
    surface: Colors.white,
  ),
  scaffoldBackgroundColor: surface,
  fontFamily: 'Roboto',
  appBarTheme: const AppBarTheme(
    backgroundColor: Colors.white,
    foregroundColor: ink,
    elevation: 0,
    surfaceTintColor: Colors.white,
  ),
  cardTheme: CardThemeData(
    color: Colors.white,
    elevation: 0,
    margin: const EdgeInsets.symmetric(vertical: 5),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: line),
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: const BorderSide(color: line),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: const BorderSide(color: line),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 46),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    ),
  ),
  navigationBarTheme: const NavigationBarThemeData(
    backgroundColor: Colors.white,
    indicatorColor: mint,
  ),
);

void message(BuildContext context, Object value, {bool error = false}) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(value.toString().replaceFirst('Exception: ', '')),
        backgroundColor: error ? Colors.red.shade800 : green,
      ),
    );
Future<bool> confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;

class Panel extends StatelessWidget {
  final Widget child;
  const Panel({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );
}

class Empty extends StatelessWidget {
  final String text;
  const Empty(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(32),
    child: Center(
      child: Column(
        children: [
          const Icon(Icons.inbox_outlined, size: 36, color: muted),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: muted),
          ),
        ],
      ),
    ),
  );
}

class Failure extends StatelessWidget {
  final Object error;
  final VoidCallback retry;
  const Failure(this.error, this.retry, {super.key});
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      children: [
        Text(error.toString(), style: TextStyle(color: Colors.red.shade800)),
        TextButton.icon(
          onPressed: retry,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      ],
    ),
  );
}

class StatusBadge extends StatelessWidget {
  final String text;
  const StatusBadge(this.text, {super.key});
  @override
  Widget build(BuildContext context) {
    final color = switch (text) {
      'Applied' => Colors.blue.shade800,
      'Interview' || 'In progress' => Colors.deepPurple.shade700,
      'Offer' || 'Completed' || 'Paid' => green,
      'Rejected' || 'Cancelled' => Colors.red.shade800,
      'Shortlisted' || 'On hold' => Colors.orange.shade800,
      _ => muted,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class FieldSpec {
  final String key, label, type;
  final bool required, disabled;
  final Map<String, String>? choices;
  final double? min, max;
  const FieldSpec(
    this.key,
    this.label, {
    this.type = 'text',
    this.required = false,
    this.disabled = false,
    this.choices,
    this.min,
    this.max,
  });
}

Map<String, String> options(List<String> values) => {
  for (final value in values) value: value,
};
Map<String, String> choices(dynamic rows, {String label = 'name'}) => {
  for (final row in records(rows)) str(row['id']): str(row[label]),
};

class RecordEditor extends StatefulWidget {
  final String title;
  final Record initial;
  final List<FieldSpec> Function(Record) fields;
  final Future<void> Function(Record) save;
  const RecordEditor({
    super.key,
    required this.title,
    required this.initial,
    required this.fields,
    required this.save,
  });
  @override
  State<RecordEditor> createState() => _RecordEditorState();
}

class _RecordEditorState extends State<RecordEditor> {
  late Record draft = copyRecord(widget.initial);
  final form = GlobalKey<FormState>();
  bool busy = false;
  final controllers = <String, TextEditingController>{};
  @override
  void dispose() {
    for (final controller in controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void set(String key, dynamic value) {
    setState(() => draft[key] = value);
  }

  Widget field(FieldSpec f) {
    final value = draft[f.key];
    final available = f.choices;
    if (f.type == 'bool')
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(f.label),
        value: value == true,
        onChanged: f.disabled || busy ? null : (v) => set(f.key, v),
      );
    if (f.type == 'multi') {
      final selected = (value as List? ?? []).map(str).toSet();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(f.label, style: const TextStyle(fontWeight: FontWeight.w600)),
          for (final e in (available ?? {}).entries)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(e.value),
              value: selected.contains(e.key),
              onChanged: f.disabled || busy
                  ? null
                  : (v) {
                      v == true ? selected.add(e.key) : selected.remove(e.key);
                      set(f.key, selected.toList());
                    },
            ),
        ],
      );
    }
    if (available != null) {
      final current = str(value);
      final entries = {...available};
      if (current.isNotEmpty && !entries.containsKey(current))
        entries[current] = current;
      return DropdownButtonFormField<String>(
        key: ValueKey('${f.key}:$current'),
        initialValue: current.isEmpty ? null : current,
        isExpanded: true,
        decoration: InputDecoration(labelText: f.label),
        items: [
          if (!f.required)
            const DropdownMenuItem(value: '', child: Text('None')),
          for (final e in entries.entries)
            DropdownMenuItem(
              value: e.key,
              child: Text(e.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: f.disabled || busy ? null : (v) => set(f.key, v ?? ''),
        validator: (v) =>
            f.required && (v == null || v.isEmpty) ? 'Required' : null,
      );
    }
    final controller = controllers.putIfAbsent(
      f.key,
      () => TextEditingController(text: str(value)),
    );
    return TextFormField(
      controller: controller,
      enabled: !f.disabled && !busy,
      decoration: InputDecoration(
        labelText: f.label,
        suffixIcon: f.type == 'date'
            ? IconButton(
                icon: const Icon(Icons.calendar_today_outlined),
                onPressed: () async {
                  final date = await showDatePicker(
                    context: context,
                    initialDate:
                        DateTime.tryParse(controller.text) ?? DateTime.now(),
                    firstDate: DateTime(1900),
                    lastDate: DateTime(2100),
                  );
                  if (date != null) {
                    controller.text = date.toIso8601String().substring(0, 10);
                    set(f.key, controller.text);
                  }
                },
              )
            : null,
      ),
      keyboardType: f.type == 'number'
          ? const TextInputType.numberWithOptions(decimal: true)
          : f.type == 'email'
          ? TextInputType.emailAddress
          : f.type == 'phone'
          ? TextInputType.phone
          : TextInputType.text,
      maxLines: f.type == 'area' ? 3 : 1,
      obscureText: f.type == 'password' || f.type == 'currentPassword',
      onChanged: (v) {
        draft[f.key] = f.type == 'number' ? (num.tryParse(v) ?? v) : v;
      },
      validator: (v) {
        if (f.required && (v ?? '').trim().isEmpty) return 'Required';
        if (f.type == 'number' && (v ?? '').isNotEmpty) {
          final n = num.tryParse(v!);
          if (n == null ||
              f.min != null && n < f.min! ||
              f.max != null && n > f.max!)
            return 'Enter a valid amount';
        }
        if (f.type == 'date' &&
            (v ?? '').isNotEmpty &&
            DateTime.tryParse(v!) == null)
          return 'Use YYYY-MM-DD';
        if (f.type == 'password' && (v ?? '').length < 12)
          return 'Use at least 12 characters';
        return null;
      },
    );
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await widget.save(draft);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        message(context, e, error: true);
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(
      child: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final f in widget.fields(draft))
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: field(f),
              ),
            FilledButton.icon(
              onPressed: busy ? null : submit,
              icon: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: Text(busy ? 'Saving…' : 'Save'),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<bool> openEditor(
  BuildContext context,
  String title,
  Record initial,
  List<FieldSpec> Function(Record) fields,
  Future<void> Function(Record) save,
) async =>
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => RecordEditor(
          title: title,
          initial: initial,
          fields: fields,
          save: save,
        ),
      ),
    ) ??
    false;

class Info extends StatelessWidget {
  final String label;
  final dynamic value;
  const Info(this.label, this.value, {super.key});
  @override
  Widget build(BuildContext context) {
    if (value == null || str(value).isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: muted)),
          SelectableText(str(value)),
        ],
      ),
    );
  }
}
