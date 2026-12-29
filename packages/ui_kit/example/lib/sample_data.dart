import 'package:material_ui/material_ui.dart';

/// Synthetic subjects shared across selection and collection examples.
const List<String> sampleTopics = ['Design', 'Fiction', 'Nature', 'Science', 'Music', 'History'];

/// Formats display and editor swatches as eight-digit ARGB values.
String argbLabel(Color color) =>
    '#${color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';
