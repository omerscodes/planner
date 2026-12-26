import 'package:flutter/material.dart';

import '../legal.dart';

Future<void> showAndroidPrivacyPolicy(BuildContext context) => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Privacy policy'),
        content: SingleChildScrollView(
          child: SelectableText(
            '$androidPrivacyPolicy\nContact: '
            '${privacyContact.isEmpty ? 'Support contact will be provided before publication.' : privacyContact}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
