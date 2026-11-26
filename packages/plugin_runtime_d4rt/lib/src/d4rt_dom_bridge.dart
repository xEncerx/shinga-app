import 'package:d4rt/d4rt.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

const _domUri = 'package:html/dom.dart';
const _parserUri = 'package:html/parser.dart';

/// Registers the deliberately supported worker-local DOM types.
void registerD4rtDomBridge(D4rt interpreter) {
  Object parserInput(List<Object?> args) {
    args.requireExactCount(1, 'HTML parser');
    final value = args.single;
    if (value is String) return value;
    if (value is List) return value.cast<int>();
    throw ArgumentError.value(value, 'input', 'must be text or bytes');
  }

  interpreter
    ..registerLibraryFunction(
      _parserUri,
      'parse',
      (_, args, named, types) => html.parse(
        parserInput(args),
        encoding: named.optionalNullable<String?>('encoding'),
      ),
    )
    ..registerLibraryFunction(
      _parserUri,
      'parseFragment',
      (_, args, named, types) => html.parseFragment(
        parserInput(args),
        container: named.optional<String>('container', 'div'),
        encoding: named.optionalNullable<String?>('encoding'),
      ),
    );
  final nodeGetters = <String, BridgedInstanceGetterAdapter>{
    'nodeType': (_, target) => target.asTarget<dom.Node>('Node').nodeType,
    'text': (_, target) => target.asTarget<dom.Node>('Node').text,
    'parent': (_, target) => target.asTarget<dom.Node>('Node').parent,
    'parentNode': (_, target) => target.asTarget<dom.Node>('Node').parentNode,
    'firstChild': (_, target) => target.asTarget<dom.Node>('Node').firstChild,
    'nodes': (_, target) => target.asTarget<dom.Node>('Node').nodes,
    'children': (_, target) => target.asTarget<dom.Node>('Node').children,
    'attributes': (_, target) => target.asTarget<dom.Node>('Node').attributes,
  };
  final nodeSetters = <String, BridgedInstanceSetterAdapter>{
    'text': (_, target, value) => target.asTarget<dom.Node>('Node').text = value as String?,
  };
  final nodeMethods = <String, BridgedMethodAdapter>{
    'textContent': (_, target, args, named) => target
        .asTarget<dom.Node>('Node')
        .textContent(
          convertBRsToNewlines: named.optional<bool>('convertBRsToNewlines', false),
        ),
    'hasChildNodes': (_, target, args, named) => target.asTarget<dom.Node>('Node').hasChildNodes(),
  };
  final selectors = <String, BridgedMethodAdapter>{
    'querySelector': (_, target, args, named) {
      final selector = args.required<String>(0, 'selector');
      final node = target.asTarget<dom.Node>('Node');
      return switch (node) {
        dom.Document() => node.querySelector(selector),
        dom.DocumentFragment() => node.querySelector(selector),
        dom.Element() => node.querySelector(selector),
        _ => throw ArgumentError('Node does not support selectors'),
      };
    },
    'querySelectorAll': (_, target, args, named) {
      final selector = args.required<String>(0, 'selector');
      final node = target.asTarget<dom.Node>('Node');
      return switch (node) {
        dom.Document() => node.querySelectorAll(selector),
        dom.DocumentFragment() => node.querySelectorAll(selector),
        dom.Element() => node.querySelectorAll(selector),
        _ => throw ArgumentError('Node does not support selectors'),
      };
    },
  };
  void register(BridgedClass bridge) => interpreter.registerBridgedClass(bridge, _domUri);
  register(
    BridgedClass(
      nativeType: dom.Node,
      name: 'Node',
      isSubtypeOfFunc: (value) => value is dom.Node,
      getters: nodeGetters,
      setters: nodeSetters,
      methods: nodeMethods,
    ),
  );
  register(
    BridgedClass(
      nativeType: dom.Element,
      name: 'Element',
      isSubtypeOfFunc: (value) => value is dom.Element,
      getters: {
        ...nodeGetters,
        'localName': (_, target) => target.asTarget<dom.Element>('Element').localName,
        'innerHtml': (_, target) => target.asTarget<dom.Element>('Element').innerHtml,
        'outerHtml': (_, target) => target.asTarget<dom.Element>('Element').outerHtml,
        'previousElementSibling': (_, target) =>
            target.asTarget<dom.Element>('Element').previousElementSibling,
        'nextElementSibling': (_, target) =>
            target.asTarget<dom.Element>('Element').nextElementSibling,
      },
      setters: {
        ...nodeSetters,
        'innerHtml': (_, target, value) =>
            target.asTarget<dom.Element>('Element').innerHtml = value! as String,
      },
      methods: {...nodeMethods, ...selectors},
    ),
  );
  register(
    BridgedClass(
      nativeType: dom.Document,
      name: 'Document',
      isSubtypeOfFunc: (value) => value is dom.Document,
      getters: {
        ...nodeGetters,
        'documentElement': (_, target) => target.asTarget<dom.Document>('Document').documentElement,
        'head': (_, target) => target.asTarget<dom.Document>('Document').head,
        'body': (_, target) => target.asTarget<dom.Document>('Document').body,
        'outerHtml': (_, target) => target.asTarget<dom.Document>('Document').outerHtml,
      },
      setters: nodeSetters,
      methods: {...nodeMethods, ...selectors},
    ),
  );
  register(
    BridgedClass(
      nativeType: dom.DocumentFragment,
      name: 'DocumentFragment',
      isSubtypeOfFunc: (value) => value is dom.DocumentFragment,
      getters: {
        ...nodeGetters,
        'outerHtml': (_, target) =>
            target.asTarget<dom.DocumentFragment>('DocumentFragment').outerHtml,
      },
      setters: nodeSetters,
      methods: {...nodeMethods, ...selectors},
    ),
  );
  register(
    BridgedClass(
      nativeType: dom.Text,
      name: 'Text',
      isSubtypeOfFunc: (value) => value is dom.Text,
      getters: {...nodeGetters, 'data': (_, target) => target.asTarget<dom.Text>('Text').data},
      setters: nodeSetters,
      methods: nodeMethods,
    ),
  );
  register(
    BridgedClass(
      nativeType: dom.Comment,
      name: 'Comment',
      isSubtypeOfFunc: (value) => value is dom.Comment,
      getters: {
        ...nodeGetters,
        'data': (_, target) => target.asTarget<dom.Comment>('Comment').data,
      },
      setters: nodeSetters,
      methods: nodeMethods,
    ),
  );
  register(
    BridgedClass(
      nativeType: dom.DocumentType,
      name: 'DocumentType',
      isSubtypeOfFunc: (value) => value is dom.DocumentType,
      getters: nodeGetters,
      setters: nodeSetters,
      methods: nodeMethods,
    ),
  );
}
