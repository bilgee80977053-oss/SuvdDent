import 'dart:async';

import 'package:flutter/material.dart';

/// Reveal the first real field error above the keyboard, without editing the
/// form values, changing routes, or validating through a different code path.
bool validateAndRevealFirstError(
  FormState? form,
  FocusNode? Function(TextEditingController controller) focusFor,
) {
  if (form == null) return false;
  final invalidFields = form.validateGranularly();
  if (invalidFields.isEmpty) return true;
  final first = invalidFields.first;
  final field = first.widget;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!first.mounted) return;
    if (field is TextFormField && field.controller != null) {
      focusFor(field.controller!)?.requestFocus();
    }
    unawaited(
      Scrollable.ensureVisible(
        first.context,
        duration: Duration.zero,
        alignment: .1,
      ),
    );
  });
  return false;
}
