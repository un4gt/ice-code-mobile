import 'package:flutter/material.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import '../connection/connection.dart';
import '../data/model_catalog.dart';
import '../protocol/models.dart';
import 'ice_picker.dart';

/// Management shows all rows for one instance. Selection only shows visible
/// models that can run with the conversation's permission mode.
Future<ModelConfigInfo?> showModelCatalog(
  BuildContext context, {
  required Connection connection,
  String? manageInstance,
  String runtimeMode = 'approval-required',
  ModelConfigInfo? selection,
}) async {
  final generation = connection.generation;
  final result = await showModalBottomSheet<ModelConfigInfo>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: IceShellColors.of(context).sheet,
    builder: (context) => ListTileTheme.merge(
      minTileHeight: 50,
      minLeadingWidth: 20,
      horizontalTitleGap: 12,
      titleTextStyle: pickerTextStyle.copyWith(
        color: IceShellColors.of(context).ink,
      ),
      child: _ModelCatalogSheet(
        connection: connection,
        generation: generation,
        manageInstance: manageInstance,
        runtimeMode: runtimeMode,
        selection: selection,
      ),
    ),
  );
  return generation == connection.generation ? result : null;
}

class _ModelCatalogSheet extends StatefulWidget {
  const _ModelCatalogSheet({
    required this.connection,
    required this.generation,
    required this.manageInstance,
    required this.runtimeMode,
    required this.selection,
  });

  final Connection connection;
  final int generation;
  final String? manageInstance;
  final String runtimeMode;
  final ModelConfigInfo? selection;

  @override
  State<_ModelCatalogSheet> createState() => _ModelCatalogSheetState();
}

class _ModelCatalogSheetState extends State<_ModelCatalogSheet> {
  final _expanded = <String, bool>{};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final connection = widget.connection;
    final isEn = IceStrings.of(context).isEn;
    return ListenableBuilder(
      listenable: Listenable.merge([
        connection,
        connection.workspace.config,
        connection.preferences,
      ]),
      builder: (context, _) {
        if (widget.generation != connection.generation) {
          return SafeArea(
            child: ListTile(title: Text(isEn ? 'Connection changed' : '连接已切换')),
          );
        }
        final catalog = connection.modelCatalog;
        final managing = widget.manageInstance != null;
        final keyboard = MediaQuery.viewInsetsOf(context).bottom;
        final height = MediaQuery.sizeOf(context).height;
        // A landscape phone can fit just the search field and one result above the IME.
        final compact = height - keyboard < 240;
        final providers = managing
            ? catalog.config?.providers
                      .where((p) => p.instanceId == widget.manageInstance)
                      .toList() ??
                  const <ProviderCatalogInfo>[]
            : catalog.availableProviders(widget.runtimeMode);
        final title = managing
            ? '${providers.firstOrNull?.displayName ?? widget.manageInstance} · ${isEn ? 'On this device' : '本机模型'}'
            : (isEn ? 'Choose model' : '选择模型');
        final rows = <Widget>[];
        for (final provider in providers) {
          final instance = provider.instanceId;
          final models = managing
              ? catalog.models(provider)
              : catalog.visibleModels(provider);
          final matches = models
              .where(
                (model) =>
                    '${provider.displayName} $instance ${model.name} ${model.slug}'
                        .toLowerCase()
                        .contains(_query),
              )
              .toList();
          if (matches.isEmpty) continue;
          if (!managing && !compact) {
            final expanded =
                _query.isNotEmpty ||
                (_expanded[instance] ??
                    (instance == widget.selection?.instanceId ||
                        providers.length == 1));
            rows.add(
              ListTile(
                leading: ProviderBrandGlyph(
                  provider: provider.driver,
                  size: 20,
                ),
                title: Text(
                  provider.displayName,
                  style: pickerTextStyle.copyWith(fontWeight: FontWeight.w600),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${matches.length}',
                      style: TextStyle(
                        fontSize: 13,
                        color: IceShellColors.of(context).muted,
                      ),
                    ),
                    if (_query.isEmpty)
                      Icon(expanded ? Icons.expand_less : Icons.expand_more),
                  ],
                ),
                onTap: _query.isNotEmpty
                    ? null
                    : () => setState(() => _expanded[instance] = !expanded),
              ),
            );
            if (!expanded) continue;
          }
          for (final model in matches) {
            final name = model.name.isEmpty ? model.slug : model.name;
            if (managing) {
              rows.add(_managementRow(catalog, instance, model, name, isEn));
            } else {
              final selected =
                  widget.selection?.instanceId == instance &&
                  widget.selection?.model == model.slug;
              rows.add(
                ListTile(
                  contentPadding: EdgeInsets.only(
                    left: compact ? 16 : 48,
                    right: 20,
                  ),
                  title: Text(
                    compact ? '${provider.displayName} · $name' : name,
                  ),
                  selected: selected,
                  trailing: selected
                      ? const Icon(Icons.check_rounded, size: 20)
                      : null,
                  onTap: () => Navigator.of(
                    context,
                  ).pop(selected ? null : catalog.selection(instance, model)),
                ),
              );
            }
          }
        }

        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(top: compact ? 0 : 6, bottom: keyboard),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: height * .78),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!compact)
                    ListTile(
                      title: Text(
                        title,
                        style: pickerTextStyle.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      trailing: const CloseButton(),
                    ),
                  Padding(
                    key: const ValueKey('model-search'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: TextField(
                      textInputAction: TextInputAction.search,
                      style: pickerTextStyle,
                      decoration: InputDecoration(
                        hintText: isEn ? 'Search models' : '搜索模型',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        fillColor: IceShellColors.of(context).groupedCard,
                        isDense: true,
                        filled: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (query) =>
                          setState(() => _query = query.trim().toLowerCase()),
                    ),
                  ),
                  Flexible(
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 12),
                      shrinkWrap: true,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      children: rows.isNotEmpty
                          ? rows
                          : [
                              Padding(
                                padding: EdgeInsets.symmetric(
                                  vertical: compact ? 8 : 26,
                                ),
                                child: Text(
                                  isEn ? 'No matching models' : '没有匹配的模型',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _managementRow(
    ModelCatalog catalog,
    String instance,
    ProviderModelCatalog model,
    String name,
    bool isEn,
  ) {
    final hidden = catalog.isHidden(instance, model);
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              style: pickerTextStyle.copyWith(
                color: hidden ? colors.outline : colors.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (model.speedOption != null)
            FilterChip(
              label: const Text('Fast'),
              labelStyle: pickerTextStyle,
              showCheckmark: false,
              selectedColor: IceShellColors.of(context).navIndicator,
              tooltip: isEn ? 'Default Fast mode' : '默认使用 Fast',
              selected: catalog.isFast(instance, model),
              onSelected: (value) => catalog.setFast(instance, model, value),
            ),
          if (model.isCustom)
            Tooltip(
              message: isEn ? 'Custom model' : '自定义模型',
              child: const SizedBox.square(
                dimension: 48,
                child: Icon(Icons.push_pin_outlined, size: 19),
              ),
            )
          else
            IconButton(
              tooltip: hidden
                  ? (isEn ? 'Show $name' : '显示 $name')
                  : (isEn ? 'Hide $name' : '隐藏 $name'),
              color: hidden ? colors.outline : colors.primary,
              icon: Icon(
                hidden
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 21,
              ),
              onPressed: () => catalog.setHidden(instance, model, !hidden),
            ),
        ],
      ),
    );
  }
}
