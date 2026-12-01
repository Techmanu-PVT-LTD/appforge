/// Files for a new, minimal Flutter project that both the preview runtime
/// and a real `flutter build` accept.
Map<String, String> projectTemplate(String name) {
  final package = packageName(name);
  return {
    'pubspec.yaml':
        '''
name: $package
description: Built with AppForge.
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: ^3.8.0

dependencies:
  flutter:
    sdk: flutter

dev_dependencies:
  flutter_lints: ^6.0.0

flutter:
  uses-material-design: true
''',
    'analysis_options.yaml': '''
include: package:flutter_lints/flutter.yaml
''',
    '.gitignore': '''
.dart_tool/
build/
.appforge/
.flutter-plugins-dependencies
''',
    'lib/main.dart':
        '''
import 'package:material_ui/material_ui.dart';

void main() {
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  MyApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '${name.replaceAll("'", "")}',
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(
        appBar: AppBar(title: Text('${name.replaceAll("'", "")}')),
        body: Center(child: Text('Describe your app in the chat.')),
      ),
    );
  }
}
''',
  };
}

/// A valid Dart package name derived from a display name.
String packageName(String name) {
  var slug = name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  if (slug.isEmpty) slug = 'app';
  if (RegExp(r'^[0-9]').hasMatch(slug)) slug = 'app_$slug';
  return slug;
}
