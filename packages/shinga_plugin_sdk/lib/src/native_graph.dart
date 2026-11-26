import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga_plugin_sdk/src/source_models.dart';

/// Visits fields generated from the canonical SDK and localization models.
bool visitSourceNativeGraph(Object value, void Function(Object?) add) =>
    visitSourceModelsNativeGraph(value, add) ||
    visitLocaleTagNativeGraph(value, add) ||
    visitLocalizedTextNativeGraph(value, add);
