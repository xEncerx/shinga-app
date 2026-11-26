import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:build/build.dart';
import 'package:dart_style/dart_style.dart';

/// Generates traversal from the actual bridged model declarations.
Builder nativeGraphBuilder(BuilderOptions options) => _NativeGraphBuilder();

final class _NativeGraphBuilder implements Builder {
  @override
  Map<String, List<String>> get buildExtensions => const {
    '.dart': ['.native_graph.g.dart'],
  };

  @override
  Future<void> build(BuildStep step) async {
    final input = step.inputId;
    final source = await step.readAsString(input);
    final unit = parseString(content: source, path: input.path).unit;
    final declarations = unit.declarations.whereType<ClassDeclaration>();
    final classes = <String, ClassDeclaration>{
      for (final declaration in declarations) declaration.namePart.typeName.lexeme: declaration,
    };
    final bridged = classes.values.where(
      (declaration) => declaration.metadata.any((item) => item.name.name == 'D4rtBridge'),
    );
    final basename = input.pathSegments.last;
    final stem = basename.substring(0, basename.length - '.dart'.length);
    final function =
        'visit${stem.split('_').map((part) => '${part[0].toUpperCase()}${part.substring(1)}').join()}NativeGraph';
    final result = StringBuffer()
      ..writeln('// GENERATED CODE - DO NOT MODIFY BY HAND.')
      ..writeln("part of '$basename';")
      ..writeln()
      ..writeln('/// Visits the stored fields of a native model from this library.')
      ..writeln('bool $function(Object value, void Function(Object?) add) {');
    for (final declaration in bridged) {
      if (declaration.abstractKeyword != null || declaration.sealedKeyword != null) continue;
      final name = declaration.namePart.typeName.lexeme;
      result.writeln('  if (value is $name) {');
      ClassDeclaration? current = declaration;
      while (current != null) {
        for (final field in current.body.members.whereType<FieldDeclaration>()) {
          if (field.isStatic) continue;
          for (final variable in field.fields.variables) {
            result.writeln('    add(value.${variable.name.lexeme});');
          }
        }
        current = classes[current.extendsClause?.superclass.name.lexeme];
      }
      result
        ..writeln('    return true;')
        ..writeln('  }');
    }
    for (final declaration in unit.declarations.whereType<EnumDeclaration>()) {
      if (!declaration.metadata.any((item) => item.name.name == 'D4rtBridge')) continue;
      final name = declaration.namePart.typeName.lexeme;
      result
        ..writeln('  if (value is $name) {')
        ..writeln('    add(value.name);');
      for (final field in declaration.body.members.whereType<FieldDeclaration>()) {
        if (field.isStatic) continue;
        for (final variable in field.fields.variables) {
          result.writeln('    add(value.${variable.name.lexeme});');
        }
      }
      result
        ..writeln('    return true;')
        ..writeln('  }');
    }
    result
      ..writeln('  return false;')
      ..writeln('}');
    final provider = classes['SourceProviderBase'];
    if (provider != null) {
      final methods = provider.body.members
          .whereType<MethodDeclaration>()
          .where(
            (method) => !method.isGetter && !method.isSetter && !method.isStatic,
          )
          .toList(growable: false);
      result.writeln('const sourceProviderMethods = <String, SourceProviderContractMethod>{');
      for (final method in methods) {
        final name = method.name.lexeme;
        final parameters = method.parameters!.parameters;
        final parameterTypes = parameters.map((parameter) => parameter.type!.toSource()).toList();
        final quotedTypes = parameterTypes.map((type) => "'$type'").join(', ');
        result.writeln(
          "  '$name': SourceProviderContractMethod('${method.returnType!.toSource()}', "
          '[$quotedTypes], ${!method.isComplete}),',
        );
      }
      result
        ..writeln('};')
        ..writeln(
          'bool sourceProviderAcceptsParams(String method, Object? value) => switch (method) {',
        );
      for (final method in methods) {
        final parameters = method.parameters!.parameters;
        if (parameters.length > 1) throw StateError('Unsupported provider parameter shape.');
        final predicate = parameters.isEmpty
            ? 'value == null'
            : 'value is ${parameters.single.type!.toSource()}';
        result.writeln("  '${method.name.lexeme}' => $predicate,");
      }
      result
        ..writeln('  _ => false,')
        ..writeln('};')
        ..writeln(
          'bool sourceProviderAcceptsResult(String method, Object? value) => switch (method) {',
        );
      for (final method in methods) {
        final returnType = method.returnType! as NamedType;
        final resultType = returnType.typeArguments!.arguments.single.toSource();
        result.writeln("  '${method.name.lexeme}' => value is $resultType,");
      }
      result
        ..writeln('  _ => false,')
        ..writeln('};');
    }
    if (stem == 'source_models') {
      result.writeln('Map<String, Object?>? sourceModelJsonFields(Object value) {');
      for (final declaration in bridged) {
        if (declaration.abstractKeyword != null || declaration.sealedKeyword != null) continue;
        final name = declaration.namePart.typeName.lexeme;
        result.writeln('  if (value is $name) return {');
        final parent = declaration.extendsClause?.superclass.name.lexeme;
        if (parent == 'SearchValue' || parent == 'SearchField') {
          final suffix = parent == 'SearchValue' ? 'Value' : 'Field';
          final prefix = name.substring(0, name.length - suffix.length);
          final kind = '${prefix[0].toLowerCase()}${prefix.substring(1)}';
          result.writeln("    'kind': '$kind',");
        }
        ClassDeclaration? current = declaration;
        while (current != null) {
          for (final field in current.body.members.whereType<FieldDeclaration>()) {
            if (field.isStatic) continue;
            for (final variable in field.fields.variables) {
              final fieldName = variable.name.lexeme;
              if (!fieldName.startsWith('_')) result.writeln("    '$fieldName': value.$fieldName,");
            }
          }
          current = classes[current.extendsClause?.superclass.name.lexeme];
        }
        result.writeln('  };');
      }
      result
        ..writeln('  return null;')
        ..writeln('}');
    }
    final registration =
        'register${stem.split('_').map((part) => '${part[0].toUpperCase()}${part.substring(1)}').join()}GeneratedBridges';
    result.writeln(
      'void $registration(void Function(BridgedClass) addClass, '
      'void Function<T extends Enum>(BridgedEnumDefinition<T>) addEnum) {',
    );
    for (final declaration in bridged) {
      final name = declaration.namePart.typeName.lexeme;
      result.writeln('  addClass(${name[0].toLowerCase()}${name.substring(1)}Bridge);');
    }
    for (final declaration in unit.declarations.whereType<EnumDeclaration>()) {
      if (!declaration.metadata.any((item) => item.name.name == 'D4rtBridge')) continue;
      final name = declaration.namePart.typeName.lexeme;
      result.writeln('  addEnum(${name[0].toLowerCase()}${name.substring(1)}Bridge);');
    }
    result.writeln('}');
    final closed =
        'closed${stem.split('_').map((part) => '${part[0].toUpperCase()}${part.substring(1)}').join()}Types';
    result.writeln('const $closed = <String>{');
    for (final declaration in bridged) {
      if (declaration.finalKeyword != null || declaration.sealedKeyword != null) {
        result.writeln("  '${declaration.namePart.typeName.lexeme}',");
      }
    }
    result.writeln('};');
    final formatted = DartFormatter(
      languageVersion: DartFormatter.latestLanguageVersion,
      pageWidth: 100,
    ).format(result.toString());
    await step.writeAsString(input.changeExtension('.native_graph.g.dart'), formatted);
  }
}
