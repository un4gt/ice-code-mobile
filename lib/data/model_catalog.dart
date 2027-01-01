import 'dart:convert';

import '../protocol/session.dart';
import '../protocol/snapshots.dart';
import 'preferences.dart';

/// The host supplies ordering and visibility. Explicit mobile changes stay on
/// this device and are scoped to the paired host, environment and instance.
class ModelCatalog {
  ModelCatalog(this.config, this.preferences, this.profileId);

  final Configuration? config;
  final AppPreferences preferences;
  final String? profileId;

  List<ProviderCatalogInfo> availableProviders(String runtimeMode) => [
    for (final provider in config?.providers ?? const <ProviderCatalogInfo>[])
      if (provider.isAvailable &&
          (provider.supportedRuntimeModes.isEmpty ||
              provider.supportedRuntimeModes.contains(runtimeMode)))
        provider,
  ];

  String _key(String instance, String slug, String field) => jsonEncode([
    profileId,
    config?.environmentInfo.environmentId,
    instance,
    slug,
    field,
  ]);

  Iterable<String> _hostList(String instance, String field) {
    final settings = config?.settings['providerModelPreferences'];
    final provider = settings is Json ? settings[instance] : null;
    final values = provider is Json ? provider[field] : null;
    return values is List ? values.whereType<String>() : const [];
  }

  List<ProviderModelCatalog> models(ProviderCatalogInfo provider) {
    final order = _hostList(provider.instanceId, 'modelOrder');
    final bySlug = {
      for (final model in provider.models)
        if (model.slug.isNotEmpty) model.slug: model,
    };
    return [for (final slug in order) ?bySlug.remove(slug), ...bySlug.values];
  }

  bool isHiddenSlug(String instance, String slug) =>
      preferences.modelOverride(_key(instance, slug, 'hidden')) ??
      _hostList(instance, 'hiddenModels').contains(slug);

  bool isHidden(String instance, ProviderModelCatalog model) =>
      !model.isCustom && isHiddenSlug(instance, model.slug);

  Future<void> setHidden(
    String instance,
    ProviderModelCatalog model,
    bool value,
  ) async {
    if (model.isCustom) return;
    final hostHidden = _hostList(instance, 'hiddenModels').contains(model.slug);
    await preferences.setModelOverride(
      _key(instance, model.slug, 'hidden'),
      value == hostHidden ? null : value,
    );
  }

  bool isFast(String instance, ProviderModelCatalog model) {
    final speed = model.speedOption;
    if (speed == null) return false;
    return preferences.modelOverride(_key(instance, model.slug, 'fast')) ??
        speed.defaultsToFast;
  }

  Future<void> setFast(
    String instance,
    ProviderModelCatalog model,
    bool value,
  ) async {
    final speed = model.speedOption;
    if (speed == null) return;
    await preferences.setModelOverride(
      _key(instance, model.slug, 'fast'),
      value,
    );
  }

  ModelConfigInfo selection(
    String instance,
    ProviderModelCatalog model, {
    ModelConfigInfo? base,
  }) {
    final selection =
        base ?? ModelConfigInfo(instanceId: instance, model: model.slug);
    final speed = model.speedOption;
    final fast = preferences.modelOverride(_key(instance, model.slug, 'fast'));
    if (speed == null || fast == null) return selection;
    return selection.withOption(
      speed.id,
      fast ? speed.fastValue : speed.standardValue,
    );
  }

  List<ProviderModelCatalog> visibleModels(ProviderCatalogInfo provider) => [
    for (final model in models(provider))
      if (!isHidden(provider.instanceId, model)) model,
  ];

  ModelConfigInfo? newThreadDefault(
    List<ProviderCatalogInfo> providers,
    ModelConfigInfo? projectDefault,
  ) {
    final choices = {
      for (final provider in providers)
        provider.instanceId: visibleModels(provider),
    };
    if (projectDefault != null) {
      final instance = projectDefault.instanceId;
      // Older hosts can publish a project selection before the catalog.
      if ((config?.providers.isEmpty ?? true) &&
          projectDefault.model.isNotEmpty &&
          !isHiddenSlug(instance, projectDefault.model)) {
        return projectDefault;
      }
      final model = choices[instance]
          ?.where((m) => m.slug == projectDefault.model)
          .firstOrNull;
      if (model != null) {
        return selection(instance, model, base: projectDefault);
      }
    }
    for (final slug in [
      preferences.defaultModelSlug,
      preferences.fallbackModelSlug,
    ]) {
      if (slug.isEmpty) continue;
      for (final entry in choices.entries) {
        final model = entry.value
            .where((model) => model.slug == slug)
            .firstOrNull;
        if (model != null) return selection(entry.key, model);
      }
    }
    for (final entry in choices.entries) {
      if (entry.value.isEmpty) continue;
      final model =
          entry.value.where((model) => model.isDefault).firstOrNull ??
          entry.value.first;
      return selection(entry.key, model);
    }
    return null;
  }
}
