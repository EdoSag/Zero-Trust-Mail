import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/mail_prefs.dart';
import '../compose/draft.dart';
import '../protocol/mail_backend.dart';
import '../suite/address_book.dart';

/// The text after the last comma or semicolon: the address being typed.
({String done, String typing}) splitTyping(String text) {
  final cut = text.lastIndexOf(RegExp('[,;]'));
  return cut < 0
      ? (done: '', typing: text)
      : (done: text.substring(0, cut + 1), typing: text.substring(cut + 1));
}

/// Addresses offered under a recipient field while the user types one.
class AddressSuggestions extends ConsumerStatefulWidget {
  const AddressSuggestions({
    super.key,
    required this.controller,
    required this.accountId,
    this.skip = const {},
  });

  final TextEditingController controller;
  final String accountId;

  /// Addresses never offered (the user's own).
  final Set<String> skip;

  @override
  ConsumerState<AddressSuggestions> createState() => _AddressSuggestionsState();
}

class _AddressSuggestionsState extends ConsumerState<AddressSuggestions> {
  Timer? _wait;
  List<MailAddress> _found = const [];
  String _for = '';

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    _changed();
  }

  @override
  void didUpdateWidget(AddressSuggestions old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
      _changed();
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final typing = splitTyping(widget.controller.text).typing.trim();
    if (typing == _for) return;
    _for = typing;
    _wait?.cancel();
    if (typing.length < 2) {
      if (_found.isNotEmpty) setState(() => _found = const []);
      return;
    }
    _wait = Timer(const Duration(milliseconds: 250), () async {
      final contacts =
          ref.read(mailPrefsProvider).value?.contactsLookup ?? false;
      final already = {
        for (final a in parseAddresses(widget.controller.text).valid)
          a.email.toLowerCase(),
      };
      final found = await ref
          .read(addressBookProvider)
          .suggest(
            widget.accountId,
            typing,
            contacts: contacts,
            skip: {...widget.skip, ...already},
          );
      if (!mounted || _for != typing) return;
      setState(() => _found = found);
    });
  }

  void _pick(MailAddress a) {
    final parts = splitTyping(widget.controller.text);
    final before = parts.done.isEmpty ? '' : '${parts.done.trimRight()} ';
    final text = '$before${formatAddresses([a])}, ';
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() => _found = const []);
  }

  @override
  Widget build(BuildContext context) {
    // Kept loaded, so the choice is known when the user types.
    ref.watch(mailPrefsProvider);
    if (_found.isEmpty) return const SizedBox.shrink();
    return Material(
      key: const Key('address-suggestions'),
      elevation: 2,
      borderRadius: BorderRadius.circular(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final a in _found)
            ListTile(
              key: ValueKey('suggest-${a.email}'),
              dense: true,
              leading: const Icon(Icons.person_outline),
              title: Text(
                a.name.isEmpty ? a.email : a.name,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: a.name.isEmpty
                  ? null
                  : Text(a.email, overflow: TextOverflow.ellipsis),
              onTap: () => _pick(a),
            ),
        ],
      ),
    );
  }
}
