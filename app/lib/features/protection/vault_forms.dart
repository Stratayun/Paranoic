part of 'android_vaults.dart';

/// Fields typed once and cleared right away; [onSubmit] returns an error to show or null.
class _SecretForm extends StatefulWidget {
  const _SecretForm({
    required this.fields,
    required this.button,
    required this.onSubmit,
    this.secret = true,
    this.generateNewIndices,
    this.onGenerate,
  });
  final List<String> fields;
  final String button;
  final bool secret;
  final (int, int)? generateNewIndices;
  final Future<String> Function(bool passphrase)? onGenerate;
  final Future<String?> Function(List<String>) onSubmit;

  @override
  State<_SecretForm> createState() => _SecretFormState();
}

class _SecretFormState extends State<_SecretForm> {
  late final _controllers = [for (final _ in widget.fields) TextEditingController()];
  bool _busy = false;
  bool _reveal = false;
  bool _generated = false;
  String? _error;

  @override
  void dispose() {
    for (final c in _controllers) {
      c.clear();
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || _controllers.any((c) => c.text.isEmpty)) return;
    final values = [for (final c in _controllers) c.text];
    for (final c in _controllers) {
      c.clear();
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final error = await widget.onSubmit(values);
      if (mounted) setState(() => _error = error);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = androidSecureError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < widget.fields.length; i++)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Glass2(depth: 1, radius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 14), child: TextField(controller: _controllers[i], enabled: !_busy,
                  obscureText: widget.secret && !_reveal, enableSuggestions: false, autocorrect: false, enableIMEPersonalizedLearning: false,
                  style: ts(14.5), cursorColor: Palette.accent,
                  onSubmitted: (_) => _submit(), decoration: InputDecoration(border: InputBorder.none, hintText: widget.fields[i])))),
        if (widget.generateNewIndices case (final a, final b)?)
          if (widget.onGenerate case final gen?) ...[
            PasswordGenRow(
              enabled: !_busy,
              onGenerate: gen,
              onPicked: (secret) {
                _controllers[a].text = secret;
                _controllers[b].text = secret;
                setState(() {
                  _reveal = true;
                  _generated = true;
                  _error = null;
                });
              },
            ),
            if (_generated)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
                child: Text(t.passGenGeneratedHint, style: ts(11.5, color: Palette.sand)),
              ),
          ],
        if (_error case final error?) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(error, style: ts(12, color: Palette.sand))),
        const SizedBox(height: 6),
        AccentButton(label: _busy ? t.commonPleaseWait : widget.button, icon: 'key', onTap: _submit),
      ]);
}

/// Rename sheet form for an entry inside an open encrypted folder.
class _RenameEntryForm extends StatefulWidget {
  const _RenameEntryForm({required this.initial, required this.onSubmit});
  final String initial;
  final ValueChanged<String> onSubmit;

  @override
  State<_RenameEntryForm> createState() => _RenameEntryFormState();
}

class _RenameEntryFormState extends State<_RenameEntryForm> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.clear();
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final next = _controller.text.trim();
    if (next.isEmpty) return;
    widget.onSubmit(next);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Glass2(
          depth: 1,
          radius: 14,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 255,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            style: ts(15),
            cursorColor: Palette.accent,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(border: InputBorder.none, counterText: ''),
          ),
        ),
        const SizedBox(height: 12),
        AccentButton(label: t.commonDone, icon: 'check', onTap: _submit),
      ]);
}
