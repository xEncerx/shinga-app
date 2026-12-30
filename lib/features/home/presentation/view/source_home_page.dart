import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/home/presentation/state/state.dart';
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/titles/titles.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Source-ordered sections with persistent search access.
@RoutePage()
final class SourceHomePage extends StatelessWidget {
  /// Opens one concrete installation's home.
  const SourceHomePage({required this.source, super.key});

  /// Source used for navigation and execution.
  final SourceReference source;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => SourceHomeCubit(
      context.deps.pluginManager,
      context.deps.sourceCatalog,
      source: source,
    ),
    child: _SourceHomeBody(source: source),
  );
}

class _SourceHomeBody extends StatelessWidget {
  const _SourceHomeBody({required this.source});

  final SourceReference source;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final name =
        context.deps.pluginManager.installed
            .where((p) => p.reference == source)
            .firstOrNull
            ?.manifest
            .name ??
        source.pluginId;

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: SaText(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actionsPadding: const EdgeInsetsDirectional.only(end: AppSpacing.s12),
        automaticallyImplyLeading: false,
        leading: const SaBackButton(),
        actions: [
          SaIconButton.standard(
            tooltip: t.search.title,
            icon: AppIcons.search,
            onPressed: () => context.router.push(SearchRoute(source: source)),
          ),
          SaIconButton.standard(
            tooltip: t.plugins.settings.title,
            icon: AppIcons.settings,
            onPressed: () => context.router.push(PluginInfoRoute(reference: source)),
          ),
        ],
      ),
      body: BlocConsumer<SourceHomeCubit, SourceHomeState>(
        listenWhen: (previous, current) => previous.notice != current.notice,
        listener: (context, state) {
          final failure = state.unexpectedFailure
              ? const UnknownFailure()
              : switch (state.result) {
                  SourceFailure<CatalogHome>(:final reason) => reason,
                  _ => null,
                };
          if (failure != null) {
            ScaffoldMessengerHelper.showError(
              context: context,
              title: t.home.partialFailure,
              subtitle: failure.toMessage(t).description,
            );
          }
        },
        builder: (context, state) {
          final sections = state.home?.sections ?? const <CatalogHomeSection>[];
          final items = sections.expand((s) => s.items).toList();
          Widget important() {
            if (state.loading) return const Center(child: SaLoadingIndicator());
            if (state.unexpectedFailure) {
              return SaStateMessage.error(
                title: t.home.failed,
                description: const UnknownFailure().toMessage(t).description,
                buttonText: t.common.retry,
                onPressed: context.read<SourceHomeCubit>().reload,
              );
            }
            if (state.result case SourceFailure<CatalogHome>(:final reason)) {
              return SaStateMessage.error(
                title: t.home.failed,
                description: reason.toMessage(t).description,
                buttonText: t.common.retry,
                onPressed: context.read<SourceHomeCubit>().reload,
              );
            }
            if (state.result is SourceUnsupported<CatalogHome>) {
              return SaStateMessage.info(title: t.home.unsupported);
            }
            return SaStateMessage.empty(title: t.home.empty);
          }

          return CatalogTitles(
            items: items,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: RefreshIndicator(
                  onRefresh: context.read<SourceHomeCubit>().reload,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverSafeArea(
                        top: false,
                        minimum: EdgeInsets.symmetric(
                          horizontal: context.isPhone ? AppSpacing.s16 : AppSpacing.s24,
                          vertical: AppSpacing.s16,
                        ),
                        sliver: SliverMainAxisGroup(
                          slivers: [
                            if (items.isEmpty)
                              SliverFillRemaining(hasScrollBody: false, child: important())
                            else
                              for (final section in sections) ...[
                                SliverToBoxAdapter(
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: AppSpacing.s12),
                                    child: SaText(
                                      section.title.resolveLocale(t),
                                      style: AppTextStyle.titleMedium.emphasized,
                                    ),
                                  ),
                                ),
                                if (section.items.isEmpty)
                                  SliverToBoxAdapter(
                                    child: SaStateMessage.empty(title: t.home.empty, compact: true),
                                  )
                                else if (section.layout == CatalogHomeLayout.carousel)
                                  SliverToBoxAdapter(
                                    child: CatalogTitleCarousel(
                                      items: section.items,
                                      onActivate: (item) => context.router.push(
                                        TitleDetailRoute(
                                          target: TitleDetailTarget.source(item.reference),
                                        ),
                                      ),
                                    ),
                                  )
                                else
                                  SliverGrid.builder(
                                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                                      maxCrossAxisExtent: 180,
                                      mainAxisExtent: TitleCard.defaultHeight,
                                      crossAxisSpacing: AppSpacing.s8,
                                      mainAxisSpacing: AppSpacing.s8,
                                    ),
                                    itemCount: section.items.length,
                                    itemBuilder: (context, index) => Center(
                                      child: CatalogTitleButton(
                                        item: section.items[index],
                                        onActivate: (item) => context.router.push(
                                          TitleDetailRoute(
                                            target: TitleDetailTarget.source(item.reference),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.s24)),
                              ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
