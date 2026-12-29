import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/home/presentation/state/state.dart';
import 'package:shinga/features/home/presentation/widgets/home_title_carousel.dart';
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/titles/titles.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Combined source home, grouped by meaning rather than provider.
@RoutePage()
final class HomePage extends StatelessWidget {
  /// Creates the global feed.
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => HomeFeedCubit(
      context.deps.pluginManager,
      context.deps.sourceCatalog,
    ),
    child: const _HomeBody(),
  );
}

class _HomeBody extends StatelessWidget {
  const _HomeBody();

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return SaNavigationScaffold(
      appBar: AppBar(
        title: TitleSearchBar(
          onTap: () => context.router.push(SearchRoute()),
        ),
      ),
      body: BlocConsumer<HomeFeedCubit, HomeFeedState>(
        listenWhen: (previous, current) =>
            previous.notice != current.notice && current.partialFailure != null,
        listener: (context, state) => ScaffoldMessengerHelper.showError(
          context: context,
          title: t.home.partialFailure,
          subtitle: state.partialFailure!.toMessage(t).description,
        ),
        builder: (context, state) {
          if (state.status != HomeFeedStatus.content) {
            return SafeArea(
              top: false,
              child: Center(
                child: switch (state.status) {
                  HomeFeedStatus.loading => const SaLoadingIndicator(),
                  HomeFeedStatus.noSources => SaStateMessage.info(
                    title: t.home.noSources.title,
                    description: t.home.noSources.description,
                  ),
                  HomeFeedStatus.unsupported => SaStateMessage.info(title: t.home.unsupported),
                  HomeFeedStatus.empty => SaStateMessage.empty(title: t.home.empty),
                  _ => SaStateMessage.error(
                    title: t.home.failed,
                    description: t.home.connectionAdvice,
                    buttonText: t.common.retry,
                    onPressed: context.read<HomeFeedCubit>().reload,
                  ),
                },
              ),
            );
          }
          return CatalogTitles(
            items: {
              for (final item in state.carousel) item.reference: item,
              for (final items in state.groups.values)
                for (final item in items) item.reference: item,
            }.values.toList(),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: LayoutBuilder(
                  builder: (_, constraints) {
                    final kinds = CatalogHomeKind.values
                        .where(
                          (kind) =>
                              kind != CatalogHomeKind.custom &&
                              (state.groups[kind]?.isNotEmpty ?? false),
                        )
                        .toList();
                    final wide = constraints.maxWidth >= AppBreakpoints.tablet;
                    return CustomScrollView(
                      slivers: [
                        SliverSafeArea(
                          top: false,
                          sliver: SliverMainAxisGroup(
                            slivers: [
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.all(AppSpacing.s12),
                                  child: HomeTitleCarousel(items: state.carousel),
                                ),
                              ),
                              if (wide)
                                SliverPadding(
                                  padding: const EdgeInsets.all(AppSpacing.s12),
                                  sliver: SliverList.builder(
                                    itemCount:
                                        kinds
                                            .map((kind) => state.groups[kind]!.length)
                                            .fold<int>(0, (a, b) => a > b ? a : b) +
                                        1,
                                    itemBuilder: (context, row) => Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        for (final kind in kinds)
                                          Expanded(
                                            child: Padding(
                                              padding: const EdgeInsets.all(AppSpacing.s4),
                                              child: row == 0
                                                  ? SaText(
                                                      kind.i18n,
                                                      style: AppTextStyle.titleMedium,
                                                    )
                                                  : row - 1 < state.groups[kind]!.length
                                                  ? CatalogTitleButton(
                                                      item: state.groups[kind]![row - 1],
                                                      onActivate: (item) => context.router.push(
                                                        TitleDetailRoute(
                                                          target: TitleDetailTarget.source(
                                                            item.reference,
                                                          ),
                                                        ),
                                                      ),
                                                      tile: true,
                                                    )
                                                  : const SizedBox.shrink(),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                )
                              else
                                SliverList.builder(
                                  itemCount: kinds.length,
                                  itemBuilder: (context, index) {
                                    final kind = kinds[index];
                                    return Padding(
                                      padding: const EdgeInsets.all(AppSpacing.s12),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        spacing: AppSpacing.s8,
                                        children: [
                                          SaText(kind.i18n, style: AppTextStyle.titleMedium),
                                          CatalogTitleCarousel(
                                            items: state.groups[kind]!,
                                            onActivate: (item) => context.router.push(
                                              TitleDetailRoute(
                                                target: TitleDetailTarget.source(item.reference),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
