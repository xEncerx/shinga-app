import 'dart:async';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shinga/features/sync/application/sync_outcome.dart';
import 'package:shinga/features/sync/data/invitation_image.dart';
import 'package:shinga/features/sync/presentation/state/sync_controller.dart';
import 'package:shinga/features/sync/presentation/view/sync_page.dart';
import 'package:shinga/features/sync/presentation/widgets/invitation_code.dart';
import 'package:shinga/features/sync/presentation/widgets/sync_controls.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:shinga_cloud/shinga_cloud.dart' show NearbyDevice;
import 'package:ui_kit/ui_kit.dart';

// Nested tabs retain their routes. Follow the active page hierarchy rather
// than treating disposal, a native picker or a pageless dialog as navigation.
mixin _PairingVisibility<T extends StatefulWidget> on State<T> {
  final _owners = <(RoutingController, LocalKey)>[];
  bool _visible = false;
  bool _owned = false;

  void visibilityChanged(bool visible);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    RoutingController? owner = context.router;
    var key = context.routeData.key;
    if (_owners.firstOrNull == (owner, key)) return;
    _detach();
    // Tab switches can update only the tab controller (the root URL need
    // not change). Observe each stack and tab that owns this particular page.
    while (owner != null) {
      _owners.add((owner, key));
      owner.addListener(_changed);
      key = owner.routeData.key;
      owner = owner.parent<RoutingController>();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _changed());
  }

  void _changed() {
    if (!mounted || _owners.isEmpty) return;
    final visible = _owners.every((item) => item.$1.current.key == item.$2);
    if (visible == _visible) return;
    _visible = visible;
    scheduleMicrotask(() {
      if (mounted && _visible == visible && _owned != visible) {
        _owned = visible;
        visibilityChanged(visible);
      }
    });
  }

  void _detach() {
    for (final (owner, _) in _owners) {
      owner.removeListener(_changed);
    }
    _owners.clear();
  }

  @override
  void dispose() {
    _detach();
    if (_owned) visibilityChanged(false);
    super.dispose();
  }
}

/// Inviter surface: one live capability for QR, private link and nearby.
@RoutePage()
class SyncInvitePage extends StatefulWidget {
  /// Opens one temporary pairing window.
  const SyncInvitePage({super.key});
  @override
  State<SyncInvitePage> createState() => _SyncInvitePageState();
}

class _SyncInvitePageState extends State<SyncInvitePage> with _PairingVisibility {
  late final SyncCubit _sync = context.read<SyncCubit>();
  String? _prompt;
  DialogRoute<bool>? _dialog;
  bool _opened = false;
  @override
  void visibilityChanged(bool visible) {
    if (visible) {
      if (!_opened) unawaited(_sync.invite());
      _opened = true;
    } else if (_opened) {
      final dialog = _dialog;
      if (dialog != null && dialog.isActive) {
        scheduleMicrotask(() {
          if (dialog.isActive) dialog.navigator?.removeRoute(dialog);
        });
      }
      unawaited(_sync.withdraw());
    }
  }

  Future<void> _approve(SyncState state) async {
    if (!_visible || _prompt != null || state.requests.isEmpty || state.busy) return;
    final request = state.requests.first;
    _prompt = request.request;
    final t = context.t;
    final pairT = t.sync.pair;
    final dialog = _dialog = DialogRoute<bool>(
      context: context,
      builder: (context) => BlocListener<SyncCubit, SyncState>(
        listener: (context, state) {
          final route = ModalRoute.of(context)!;
          if (!state.requests.contains(request) && route.isActive) {
            route.navigator?.removeRoute(route);
          }
        },
        child: SaAppDialog(
          icon: deviceIcon(request.device == 'android' ? 'android' : null),
          title: SaText(request.name),
          content: SaText('${deviceLabel(t, request.device)}\n\n${pairT.approve}'),
          scrollable: true,
          actions: [
            SaButton.text(
              onPressed: () => Navigator.pop(context, false),
              label: SaText(pairT.reject),
            ),
            SaButton.filled(
              onPressed: () => Navigator.pop(context, true),
              label: SaText(t.common.add),
            ),
          ],
        ),
      ),
    );
    final answer = await Navigator.of(context, rootNavigator: true).push(dialog);
    _dialog = null;
    if (!mounted) return;
    if (_visible &&
        answer != null &&
        _sync.state.requests.any((r) => r.request == request.request)) {
      await _sync.decide(request, accept: answer);
      if (answer && mounted && _sync.state.expires == null) await context.router.maybePop();
    }
    _prompt = null;
    if (mounted && answer != null && _sync.state.problem == null) await _approve(_sync.state);
  }

  Future<void> _share(bool copy) async {
    final link = _sync.invitation;
    if (link == null) return;
    final pairT = context.t.sync.pair;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (copy) {
        await Clipboard.setData(ClipboardData(text: link));
        messenger.showSnackBar(SnackBar(content: SaText(pairT.copied)));
      } else {
        final result = await SharePlus.instance.share(ShareParams(text: link));
        if (result.status == ShareResultStatus.unavailable) {
          messenger.showSnackBar(SnackBar(content: SaText(pairT.shareFailed)));
        }
      }
    } on PlatformException {
      messenger.showSnackBar(SnackBar(content: SaText(pairT.shareFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final syncT = t.sync;
    final pairT = syncT.pair;
    return SaNavigationScaffold(
      appBar: AppBar(title: SaText(syncT.invite), leading: const SaBackButton()),
      body: BlocConsumer<SyncCubit, SyncState>(
        listener: (_, state) => _approve(state),
        builder: (context, state) {
          final link = _sync.invitation;
          return SyncBody(
            child: Column(
              spacing: AppSpacing.s12,
              children: [
                if (state.problem != null) SyncAlert(state),
                if (link != null && state.expires != null)
                  SyncColumns(
                    first: Column(
                      spacing: AppSpacing.s12,
                      children: [
                        Semantics(
                          label: pairT.qr,
                          excludeSemantics: true,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 328),
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: InvitationCode(link),
                            ),
                          ),
                        ),
                        SaText(state.name ?? '', style: AppTextStyle.titleSmall),
                      ],
                    ),
                    second: Column(
                      spacing: AppSpacing.s12,
                      children: [
                        SaText(
                          state.discoveryFailed ? pairT.discovery : pairT.visible,
                          textAlign: TextAlign.center,
                        ),
                        if (state.discoveryFailed)
                          SaButton.text(
                            onPressed: state.busy ? null : _sync.retry,
                            label: SaText(t.common.retry),
                          ),
                        _Remaining(state.expires!),
                        Wrap(
                          spacing: AppSpacing.s8,
                          runSpacing: AppSpacing.s8,
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SyncAction(pairT.share, AppIcons.share, () => _share(false)),
                            SaIconButton.tonal(
                              tooltip: pairT.copy,
                              onPressed: () => _share(true),
                              icon: AppIcons.copy,
                            ),
                          ],
                        ),
                        if (state.requests.isNotEmpty)
                          SaButton.outlined(
                            onPressed: () => _approve(state),
                            label: SaText(state.requests.first.name),
                          ),
                      ],
                    ),
                  )
                else if (state.busy)
                  const SaLoadingIndicator()
                else if (state.member != null) ...[
                  SaText(
                    state.problem == null ? pairT.expired : pairT.network,
                    textAlign: TextAlign.center,
                  ),
                  SyncAction(
                    pairT.newInvite,
                    const SaIconSource.huge(HugeIconsStrokeRounded.refresh04),
                    _sync.invite,
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Remaining extends StatelessWidget {
  const _Remaining(this.deadline);
  final DateTime deadline;
  @override
  Widget build(BuildContext context) => StreamBuilder<int>(
    stream: Stream.periodic(const Duration(seconds: 1), (i) => i),
    builder: (_, snapshot) {
      final seconds = deadline.difference(DateTime.now()).inSeconds.clamp(0, 600);
      return SaText('${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}');
    },
  );
}

/// Joining surface with explicit nearby selection, private paste and QR input.
@RoutePage()
class SyncJoinPage extends StatefulWidget {
  /// Receives the suggested name chosen before entering this route.
  const SyncJoinPage({required this.name, super.key});

  /// Human-readable name, never a peer key.
  final String name;
  @override
  State<SyncJoinPage> createState() => _SyncJoinPageState();
}

class _SyncJoinPageState extends State<SyncJoinPage> with _PairingVisibility {
  String? _readProblem;
  @override
  void visibilityChanged(bool visible) {
    unawaited(_sync.browse(visible));
  }

  late final SyncCubit _sync = context.read<SyncCubit>();
  bool _choosing = false;
  bool _cameraAvailable = false;

  Future<void> _detectCamera() async {
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      if (mounted && info.systemFeatures.contains('android.hardware.camera.any')) {
        setState(() => _cameraAvailable = true);
      }
    } on PlatformException {
      // Image and clipboard remain available when hardware can't be queried.
      return;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && Platform.isAndroid) unawaited(_detectCamera());
    });
  }

  Future<String?> _image() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(extensions: ['png', 'jpg', 'jpeg', 'webp']),
      ],
    );
    if (file == null) return null;
    if (await file.length() > 8 * 1024 * 1024) return '';
    return await compute(readInvitationImage, await file.readAsBytes()) ?? '';
  }

  Future<String?> _scan() => showDialog<String>(context: context, builder: (_) => const _Camera());
  Future<String?> _paste() async =>
      (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';

  Future<void> _choose({
    Future<String?> Function()? read,
    NearbyDevice? candidate,
    String? failure,
  }) async {
    if (_choosing || !_visible) return;
    setState(() {
      _choosing = true;
      _readProblem = null;
    });
    final t = context.t;
    final syncT = t.sync;
    try {
      final String? text;
      try {
        text = await read?.call();
      } on Exception {
        _readProblem = failure ?? syncT.pair.invalid;
        return;
      }
      if (!mounted || !_visible || read != null && text == null) return;
      if (text != null && (text.isEmpty || text.length > 1024)) {
        _readProblem = failure ?? syncT.pair.invalid;
        return;
      }
      final impact = await _sync.impact();
      if (!mounted || !_visible) return;
      if (impact.titles > 0 || impact.deletions) {
        final description = impact.titles == 0
            ? syncT.deletionsOnly
            : [
                syncT.mergeBody(count: impact.titles),
                if (impact.deletions) syncT.deletions,
              ].join(' ');
        if (!await confirmSync(
          context,
          title: syncT.merge,
          description: description,
          accept: syncT.join,
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.merge),
        )) {
          return;
        }
      }
      if (mounted && _visible) await _sync.join(widget.name, text: text, candidate: candidate);
    } on Exception catch (error) {
      _readProblem = SyncProblem.from(error).i18n(t);
    } finally {
      if (mounted) setState(() => _choosing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final syncT = context.t.sync;
    final pairT = syncT.pair;
    return SaNavigationScaffold(
      appBar: AppBar(title: SaText(syncT.join), leading: const SaBackButton()),
      body: BlocConsumer<SyncCubit, SyncState>(
        listener: (context, state) {
          if (state.member != null) unawaited(context.router.maybePop());
        },
        builder: (context, state) {
          final busy = _choosing || state.busy || state.blocked;
          return SyncBody(
            child: Column(
              spacing: AppSpacing.s8,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_readProblem case final message?)
                  SaText(
                    message,
                    style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
                  )
                else if (state.problem != null)
                  SyncAlert(state),
                if (state.joining)
                  const PendingJoin()
                else if (state.member == null && !state.blocked)
                  SyncColumns(
                    first: Column(
                      spacing: AppSpacing.s8,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_cameraAvailable)
                          SyncAction(
                            pairT.scan,
                            const SaIconSource.huge(HugeIconsStrokeRounded.qrCodeScan),
                            busy ? null : () => _choose(read: _scan),
                          ),
                        SaButton.tonal(
                          size: SaButtonSize.medium,
                          onPressed: busy
                              ? null
                              : () => _choose(read: _image, failure: syncT.damage.failed),
                          icon: const SaIconSource.huge(HugeIconsStrokeRounded.image01),
                          label: SaText(pairT.image),
                        ),
                        SaListTile(
                          leading: const SaIcon(
                            icon: SaIconSource.huge(HugeIconsStrokeRounded.clipboardPaste),
                          ),
                          title: SaText(pairT.paste),
                          onTap: busy ? null : () => _choose(read: _paste),
                        ),
                      ],
                    ),
                    second: Column(
                      spacing: AppSpacing.s8,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SaText(pairT.nearby, style: AppTextStyle.titleSmall),
                        if (state.discoveryFailed) ...[
                          SaText(pairT.discovery),
                          SaButton.text(
                            onPressed: busy ? null : _sync.retry,
                            label: SaText(context.t.common.retry),
                          ),
                        ] else if (!state.online && !busy)
                          SaText(pairT.network)
                        else if (state.nearby.isEmpty)
                          Row(
                            spacing: AppSpacing.s8,
                            children: [
                              const SaLoadingIndicator(),
                              Expanded(child: SaText(pairT.searching)),
                            ],
                          ),
                        for (final candidate in state.nearby)
                          SaListTile(
                            leading: const SaIcon(
                              icon: SaIconSource.huge(HugeIconsStrokeRounded.computerPhoneSync),
                            ),
                            title: SaText(candidate.name),
                            onTap: busy ? null : () => _choose(candidate: candidate),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Camera extends StatefulWidget {
  const _Camera();
  @override
  State<_Camera> createState() => _CameraState();
}

class _CameraState extends State<_Camera> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final pairT = t.sync.pair;
    return SaAppDialog(
      title: SaText(pairT.scan),
      scrollable: true,
      content: SizedBox(
        width: 360,
        height: 320,
        child: MobileScanner(
          onDetect: (capture) {
            final text = capture.barcodes
                .where((code) => code.format == BarcodeFormat.qrCode)
                .firstOrNull
                ?.rawValue;
            if (text == null || _done || !mounted) return;
            _done = true;
            Navigator.pop(context, text);
          },
          errorBuilder: (_, _) => Center(child: SaText(pairT.camera)),
        ),
      ),
      actions: [
        SaButton.text(onPressed: () => Navigator.pop(context), label: SaText(t.common.cancel)),
      ],
    );
  }
}
