import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/reader/presentation/state/reader_controller.dart';
import 'package:shinga/features/reader/presentation/widgets/web_view_navigation_bar.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:webview_guardian/webview_guardian.dart';

/// Displays a reading URL in the embedded browser.
@RoutePage()
class WebviewReaderPage extends StatefulWidget {
  /// Creates the reader for [initialUrl].
  const WebviewReaderPage({required this.initialUrl, super.key});

  /// The initial URL to load.
  final String initialUrl;

  @override
  State<WebviewReaderPage> createState() => _WebviewReaderPageState();
}

class _WebviewReaderPageState extends State<WebviewReaderPage> {
  final _reader = ReaderController();
  late final TextEditingController _urlController;
  int _routeGeneration = 0;
  Uri? _activeUrl;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.initialUrl);
    _setSystemUi(SystemUiMode.manual, overlays: [SystemUiOverlay.top]);
  }

  @override
  void didUpdateWidget(WebviewReaderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialUrl != widget.initialUrl) {
      _routeGeneration++;
      _urlController.text = widget.initialUrl;
      unawaited(_reader.controller?.loadUrl(widget.initialUrl));
    }
  }

  @override
  void dispose() {
    _routeGeneration++;
    _urlController.dispose();
    unawaited(_reader.close());
    _setSystemUi(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _setSystemUi(SystemUiMode mode, {List<SystemUiOverlay>? overlays}) {
    unawaited(
      SystemChrome.setEnabledSystemUIMode(mode, overlays: overlays).catchError(
        (Object error, StackTrace stack) => FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            context: ErrorDescription('while updating reader system UI'),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<ReaderController, ReaderState>(
    bloc: _reader,
    builder: (context, state) => PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final controller = _reader.controller;
        final generation = _routeGeneration;
        final canGoBack = await controller?.canGoBack() ?? false;
        if (!context.mounted ||
            generation != _routeGeneration ||
            !identical(controller, _reader.controller) ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        if (canGoBack) {
          await controller?.goBack();
        } else {
          _close(context);
        }
      },
      child: Scaffold(
        appBar: WebViewNavigationBar(
          urlController: _urlController,
          webViewController: _reader.controller,
          isLoading: state.isLoading,
          canGoBack: state.canGoBack,
          canGoForward: state.canGoForward,
          onStop: _reader.stopped,
          onClose: () => _close(context),
        ),
        body: Column(
          children: [
            if (state.isLoading)
              SaProgressIndicator(value: state.progress, height: 2, shouldAnimateValue: true)
            else
              const SizedBox(height: 2),
            Expanded(
              child: WebView(
                initialUrl: Uri.parse(widget.initialUrl),
                adblockService: context.deps.adBlocker,
                enablePullToRefresh: true,
                onLoadStart: (url) {
                  if (!mounted) return;
                  _routeGeneration++;
                  _activeUrl = url;
                  _reader.started();
                  _urlController.text = url?.toString() ?? '';
                },
                onLoadStop: (url) {
                  if (!mounted) return;
                  if (_activeUrl != null && url != null && url != _activeUrl) return;
                  _reader.stopped();
                  _handleNavigation(url);
                },
                onUpdateVisitedHistory: (url, _) => _handleNavigation(url),
                onProgressChanged: (progress) {
                  if (mounted) _reader.progress(progress);
                },
                onWebViewCreated: (controller) {
                  if (!mounted) return;
                  setState(() => _reader.attach(controller));
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );

  void _close(BuildContext context) => context.router.pop(_urlController.text);

  void _handleNavigation(Uri? uri) {
    if (!mounted || uri == null) return;
    final url = uri.toString();
    if (_urlController.text != url) _urlController.text = url;
    unawaited(_reader.updateNavigation());
  }
}
