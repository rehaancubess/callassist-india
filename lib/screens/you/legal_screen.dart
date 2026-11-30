import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

String get subscriptionManagementUrl =>
    defaultTargetPlatform == TargetPlatform.iOS
    ? 'https://apps.apple.com/account/subscriptions'
    : 'https://play.google.com/store/account/subscriptions';

Future<void> openSupportLink(BuildContext context, String url) async {
  try {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      return;
    }
  } catch (_) {}
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Could not open the link. Contact rehaancubes@gmail.com.',
        ),
      ),
    );
  }
}

class LegalScreen extends StatefulWidget {
  const LegalScreen({super.key, required this.title, required this.asset});
  final String title;
  final String asset;
  @override
  State<LegalScreen> createState() => _LegalScreenState();
}

class _LegalScreenState extends State<LegalScreen> {
  late Future<String> _content;

  @override
  void initState() {
    super.initState();
    _content = rootBundle.loadString(widget.asset);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: FutureBuilder<String>(
      future: _content,
      builder: (context, snapshot) => snapshot.hasData
          ? SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: SelectableText(
                snapshot.data!,
                style: const TextStyle(fontSize: 16, height: 1.6),
              ),
            )
          : snapshot.hasError
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'This document could not be loaded. Try again or contact rehaancubes@gmail.com.',
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => setState(() {
                        _content = rootBundle.loadString(widget.asset);
                      }),
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            )
          : const Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Loading document',
              ),
            ),
    ),
  );
}
