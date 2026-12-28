import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/search.dart';
import 'package:shinga/features/title_detail/presentation/source_transfer/state/transfer/transfer_controller.dart';

/// Owns the retained nested source-transfer navigation scope.
@RoutePage()
class SourceTransferPage extends StatelessWidget {
  /// Opens a saved membership with a suggested query.
  const SourceTransferPage({required this.origin, required this.query, super.key});

  /// Saved membership UUID.
  final EntryTarget origin;

  /// Suggested search draft.
  final String query;
  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => TransferCubit(context.deps.library, origin),
    child: _TransferScope(query: query, child: const _TransferShell()),
  );
}

class _TransferScope extends InheritedWidget {
  const _TransferScope({required this.query, required super.child});

  final String query;

  @override
  bool updateShouldNotify(_TransferScope oldWidget) => query != oldWidget.query;
}

class _TransferShell extends StatelessWidget {
  const _TransferShell();

  @override
  Widget build(BuildContext context) => BlocConsumer<TransferCubit, TransferState>(
    listener: (context, state) {
      if (state is TransferState$Success) {
        final route = RouteData.of(context);
        (route.router as StackRouter).removeRoute(route);
      }
    },
    builder: (context, state) =>
        PopScope(canPop: state is! TransferState$Pending, child: const AutoRouter()),
  );
}

/// Retained global or source search within the transfer flow.
@RoutePage()
class TransferSearchPage extends StatelessWidget {
  /// Creates a search entry.
  const TransferSearchPage({this.source, this.query, super.key});

  /// Source scope, or null for global search.
  final SourceReference? source;

  /// Previously executed group query.
  final String? query;

  @override
  Widget build(BuildContext context) => SearchSurface(
    source: source,
    initialQuery: query ?? context.dependOnInheritedWidgetOfExactType<_TransferScope>()!.query,
    executeInitialQuery: source != null,
    onTitle: (item) => context.router.push(TransferCandidateRoute(reference: item.reference)),
    onSource: (source, query) =>
        context.router.push(TransferSearchRoute(source: source, query: query)),
  );
}
