import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/router/app_router.dart';
import 'package:shinga/features/reader/utils/utils.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:webview_guardian/webview_guardian.dart';

/// A browser navigation bar for controlling the reader WebView.
class WebViewNavigationBar extends StatefulWidget implements PreferredSizeWidget {
  /// Creates a navigation bar connected to the supplied WebView state.
  const WebViewNavigationBar({
    required this.urlController,
    required this.webViewController,
    required this.isLoading,
    required this.canGoBack,
    required this.canGoForward,
    required this.onStop,
    required this.onClose,
    super.key,
  });

  /// Controls and displays the current URL or search query.
  final TextEditingController urlController;

  /// Controls browser navigation when the WebView is available.
  final WebViewController? webViewController;

  /// Reports whether the current page is loading.
  final bool isLoading;

  /// Whether backward navigation is available.
  final bool canGoBack;

  /// Whether forward navigation is available.
  final bool canGoForward;

  /// Records that the user stopped loading.
  final VoidCallback onStop;

  /// Called when the navigation bar's close button is pressed.
  final VoidCallback? onClose;

  @override
  Size get preferredSize => const Size.fromHeight(kMinInteractiveDimension);

  @override
  State<WebViewNavigationBar> createState() => _WebViewNavigationBarState();
}

class _WebViewNavigationBarState extends State<WebViewNavigationBar> {
  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final colorScheme = context.colors;
    final isWide = context.isTabletOrLarger;

    return AppBar(
      automaticallyImplyLeading: false,
      title: Row(
        spacing: AppSpacing.s8,
        children: [
          SaIconButton.standard(
            tooltip: t.common.close,
            icon: AppIcons.close,
            onPressed: widget.onClose,
          ),
          Expanded(
            child: SaTextField(
              controller: widget.urlController,
              hintText: t.reader.webview.hintSearchText,
              onSubmitted: _handleUrlSubmit,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              suffixIcon: !widget.isLoading
                  ? SaIconButton.standard(
                      tooltip: t.reader.webview.refresh,
                      icon: const SaIconSource.huge(HugeIconsStrokeRounded.refresh04),
                      onPressed: () => _run(widget.webViewController?.reload()),
                      // Stop loading
                    )
                  : SaIconButton.standard(
                      tooltip: t.reader.webview.stop,
                      icon: AppIcons.close,
                      onPressed: () async {
                        final controller = widget.webViewController;
                        if (controller == null) return;
                        try {
                          await controller.stopLoading();
                          if (mounted && identical(controller, widget.webViewController)) {
                            widget.onStop();
                          }
                        } on Object catch (error, stack) {
                          _report(error, stack);
                        }
                      },
                    ),
            ),
          ),
        ],
      ),
      actionsPadding: const EdgeInsets.only(right: AppSpacing.s12),
      actions: [
        if (isWide) _buildNavigationMenu(),
        PopupMenuButton<String>(
          icon: const SaIcon(icon: AppIcons.more),
          tooltip: t.reader.webview.menu,
          color: colorScheme.surface,
          offset: const Offset(0, kMinInteractiveDimension),
          onSelected: (value) async {
            switch (value) {
              case 'home':
                await _handleUrlSubmit('https://www.google.com');
              case 'adblock':
                await context.router.push(const SettingsAdBlockerRoute());
            }
          },
          itemBuilder: (context) => [
            if (!isWide) ...[
              PopupMenuItem(enabled: false, child: _buildNavigationMenu(true)),
              const PopupMenuDivider(),
            ],
            PopupMenuItem(
              value: 'home',
              child: Center(child: SaText(t.reader.webview.openHomeBrowser)),
            ),
            if (AdblockService.supportedPlatforms.contains(defaultTargetPlatform))
              PopupMenuItem(
                value: 'adblock',
                child: Center(child: SaText(t.reader.webview.adBlockerSettings)),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildNavigationMenu([bool needPopMenu = false]) {
    final t = Translations.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SaIconButton.standard(
          tooltip: t.reader.webview.back,
          icon: AppIcons.back,
          onPressed: widget.canGoBack
              ? () async {
                  if (needPopMenu) {
                    context.router.pop();
                  }
                  await _run(widget.webViewController?.goBack());
                }
              : null,
        ),
        const SizedBox(width: AppSpacing.s12),
        SaIconButton.standard(
          tooltip: t.reader.webview.forward,
          icon: AppIcons.forward,
          onPressed: widget.canGoForward
              ? () async {
                  if (needPopMenu) {
                    context.router.pop();
                  }
                  await _run(widget.webViewController?.goForward());
                }
              : null,
        ),
      ],
    );
  }

  Future<void> _handleUrlSubmit(String url) async {
    var destination = url.trim();
    if (destination.isEmpty) return;

    if (!destination.startsWith('http://') && !destination.startsWith('https://')) {
      if (destination.contains('.') && !destination.contains(' ')) {
        destination = 'https://$destination';
      } else {
        destination = buildGoogleSearchUrl(destination);
      }
    }

    await _run(widget.webViewController?.loadUrl(destination));
  }

  Future<void> _run(Future<void>? work) async {
    try {
      await work;
    } on Object catch (error, stack) {
      _report(error, stack);
    }
  }

  void _report(Object error, StackTrace stack) => FlutterError.reportError(
    FlutterErrorDetails(
      exception: StateError('Reader browser operation failed (${error.runtimeType})'),
      stack: stack,
      context: ErrorDescription('while controlling the reader browser'),
    ),
  );
}
