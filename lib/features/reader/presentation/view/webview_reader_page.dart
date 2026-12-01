import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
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
  WebViewController? _browser;
  bool _isLoading = true;
  bool _canGoBack = false;
  bool _canGoForward = false;
  double _progress = 0;
  int _navigationGeneration = 0;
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
      unawaited(_browser?.loadUrl(widget.initialUrl).catchError(_reportBrowser));
    }
  }

  @override
  void dispose() {
    _routeGeneration++;
    _urlController.dispose();
    _navigationGeneration++;
    _browser = null;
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

  void _reportBrowser(Object error, StackTrace stack) => FlutterError.reportError(
    FlutterErrorDetails(
      exception: StateError('Reader browser operation failed (${error.runtimeType})'),
      stack: stack,
      context: ErrorDescription('while controlling the reader browser'),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      final controller = _browser;
      final generation = _routeGeneration;
      bool canGoBack;
      try {
        canGoBack = await controller?.canGoBack() ?? false;
      } on Object catch (error, stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: StateError('Reader back availability failed (${error.runtimeType})'),
            stack: stack,
            context: ErrorDescription('while checking reader back navigation'),
          ),
        );
        return;
      }
      if (!context.mounted ||
          generation != _routeGeneration ||
          !identical(controller, _browser) ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      if (canGoBack) {
        try {
          await controller?.goBack();
        } on Object catch (error, stack) {
          _reportBrowser(error, stack);
        }
      } else {
        _close(context);
      }
    },
    child: Scaffold(
      appBar: WebViewNavigationBar(
        urlController: _urlController,
        webViewController: _browser,
        isLoading: _isLoading,
        canGoBack: _canGoBack,
        canGoForward: _canGoForward,
        onStop: () => setState(() => _isLoading = false),
        onClose: () => _close(context),
      ),
      body: Column(
        children: [
          if (_isLoading)
            SaProgressIndicator(value: _progress, height: 2, shouldAnimateValue: true)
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
                _navigationGeneration++;
                setState(() => _isLoading = true);
                _urlController.text = url?.toString() ?? '';
              },
              onLoadStop: (url) {
                if (!mounted) return;
                if (_activeUrl != null && url != null && url != _activeUrl) return;
                setState(() => _isLoading = false);
                _handleNavigation(url);
              },
              onUpdateVisitedHistory: (url, _) => _handleNavigation(url),
              onProgressChanged: (progress) {
                if (mounted) setState(() => _progress = progress / 100);
              },
              onWebViewCreated: (controller) {
                if (!mounted) return;
                _navigationGeneration++;
                setState(() => _browser = controller);
              },
            ),
          ),
        ],
      ),
    ),
  );

  void _close(BuildContext context) => context.router.pop(_urlController.text);

  void _handleNavigation(Uri? uri) {
    if (!mounted || uri == null) return;
    final url = uri.toString();
    if (_urlController.text != url) _urlController.text = url;
    unawaited(_updateNavigation());
  }

  Future<void> _updateNavigation() async {
    final generation = ++_navigationGeneration;
    final browser = _browser;
    try {
      final results = await Future.wait<bool>([
        browser?.canGoBack() ?? Future.value(false),
        browser?.canGoForward() ?? Future.value(false),
      ]);
      if (!mounted || generation != _navigationGeneration || !identical(browser, _browser)) return;
      setState(() {
        _canGoBack = results[0];
        _canGoForward = results[1];
      });
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: StateError('Reader navigation availability failed (${error.runtimeType})'),
          stack: stack,
          context: ErrorDescription('while updating reader navigation'),
        ),
      );
    }
  }
}
