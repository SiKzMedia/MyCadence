import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mycadence/core/app_theme.dart';
import 'package:mycadence/models/app_settings.dart';
import 'package:mycadence/services/android_media.dart';
import 'package:mycadence/ui/android_folder_browser.dart';
import 'package:mycadence/ui/widgets/controls.dart';

const String _internal = '/storage/emulated/0';
const String _card = '/storage/1A2B-3C4D';

Future<List<FolderEntry>> _lister(String path) async {
  if (path == '$_internal/Locked') throw StateError('denied');
  return switch (path) {
    _internal => const <FolderEntry>[
      FolderEntry(name: 'Download', path: '$_internal/Download'),
      FolderEntry(name: 'Locked', path: '$_internal/Locked'),
      FolderEntry(name: 'Music', path: '$_internal/Music'),
    ],
    '$_internal/Music' => const <FolderEntry>[
      FolderEntry(name: 'Rock', path: '$_internal/Music/Rock'),
    ],
    _card => const <FolderEntry>[
      FolderEntry(name: 'Music', path: '$_card/Music'),
    ],
    _ => const <FolderEntry>[],
  };
}

/// Hosts a button that opens the browser and keeps its future result.
class _Host extends StatefulWidget {
  const _Host({required this.roots, this.initial});

  final List<String> roots;
  final String? initial;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  String? result;
  bool closed = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextButton(
              key: const ValueKey<String>('open-browser'),
              onPressed: () async {
                final picked = await showAndroidFolderBrowser(
                  context,
                  roots: widget.roots,
                  initial: widget.initial,
                  lister: _lister,
                );
                if (!mounted) return;
                setState(() {
                  result = picked;
                  closed = true;
                });
              },
              child: const Text('open'),
            ),
            if (closed) Text('result:${result ?? 'null'}'),
          ],
        ),
      ),
    );
  }
}

Future<_HostState> _open(
  WidgetTester tester, {
  List<String> roots = const <String>[_internal],
  String? initial,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: _Host(roots: roots, initial: initial),
    ),
  );
  await tester.tap(find.byKey(const ValueKey<String>('open-browser')));
  await tester.pumpAndSettle();
  return tester.state<_HostState>(find.byType(_Host));
}

PillButton _chooseButton(WidgetTester tester) {
  return tester.widget<PillButton>(
    find.byKey(const ValueKey<String>('android-folder-choose')),
  );
}

void main() {
  setUp(() {
    AppColors.apply();
    AppLook.design = UiDesign.minimal;
  });

  tearDown(() {
    AppColors.apply(design: UiDesign.classic);
    AppLook.design = UiDesign.classic;
  });

  group('AndroidMedia.storageRoots', () {
    test('finds internal storage and SD cards and drops duplicates', () async {
      final roots = await AndroidMedia.storageRoots(<String>[
        '/storage/emulated/0/Music',
        '/storage/1A2B-3C4D/Music/Rock',
        '/storage/1A2B-3C4D',
        '/storage/emulated',
        '/storage/self/primary/Music',
        '/storage',
        'relative/path',
      ], exists: (path) => path == _internal || path == _card);
      expect(roots, <String>[_internal, _card]);
    });

    test('skips roots that are not folders on the device', () async {
      final roots = await AndroidMedia.storageRoots(const <String>[
        '/storage/1A2B-3C4D/Music',
      ], exists: (path) => path == _internal);
      expect(roots, <String>[_internal]);
    });
  });

  group('Android folder browser', () {
    testWidgets('opens a folder, goes up and returns the chosen folder', (
      tester,
    ) async {
      final host = await _open(tester);
      expect(find.byKey(const ValueKey('android-folder-browser')), findsOne);
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Music'), findsOneWidget);
      expect(find.text('Internal storage'), findsOneWidget);
      // The top of the storage cannot be added as a music folder.
      expect(_chooseButton(tester).onPressed, isNull);
      expect(
        tester
            .widget<AppIconButton>(
              find.byKey(const ValueKey('android-folder-up')),
            )
            .onPressed,
        isNull,
      );

      await tester.tap(
        find.byKey(const ValueKey('android-folder-entry-Music')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rock'), findsOneWidget);
      expect(find.text('Internal storage / Music'), findsOneWidget);
      expect(_chooseButton(tester).onPressed, isNotNull);

      await tester.tap(find.byKey(const ValueKey('android-folder-up')));
      await tester.pumpAndSettle();
      expect(find.text('Music'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('android-folder-entry-Music')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('android-folder-choose')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('android-folder-browser')),
        findsNothing,
      );
      expect(host.result, '$_internal/Music');
      expect(find.text('result:$_internal/Music'), findsOneWidget);
    });

    testWidgets('switches between internal storage and an SD card', (
      tester,
    ) async {
      final host = await _open(tester, roots: const <String>[_internal, _card]);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('android-folder-path')))
            .data,
        'Internal storage',
      );
      expect(
        find.byKey(const ValueKey('android-folder-root-$_card')),
        findsOne,
      );

      await tester.tap(
        find.byKey(const ValueKey('android-folder-root-$_card')),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('android-folder-path')))
            .data,
        'SD card · 1A2B-3C4D',
      );
      await tester.tap(
        find.byKey(const ValueKey('android-folder-entry-Music')),
      );
      await tester.pumpAndSettle();
      expect(find.text('SD card · 1A2B-3C4D / Music'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('android-folder-choose')));
      await tester.pumpAndSettle();
      expect(host.result, '$_card/Music');
    });

    testWidgets('starts in the given folder and explains locked folders', (
      tester,
    ) async {
      await _open(tester, initial: '$_internal/Music');
      expect(find.text('Rock'), findsOneWidget);
      expect(find.text('Internal storage / Music'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('android-folder-up')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('android-folder-entry-Locked')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('This folder cannot be read. Choose another one.'),
        findsOneWidget,
      );
      expect(_chooseButton(tester).onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('android-folder-up')));
      await tester.pumpAndSettle();
      expect(find.text('Download'), findsOneWidget);
    });

    testWidgets('cancel closes the browser without a result', (tester) async {
      final host = await _open(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('android-folder-browser')),
        findsNothing,
      );
      expect(host.result, isNull);
      expect(find.text('result:null'), findsOneWidget);
    });

    testWidgets('fits a phone screen with many folders', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                key: const ValueKey<String>('open-many'),
                onPressed: () => showAndroidFolderBrowser(
                  context,
                  roots: const <String>[_internal],
                  lister: (path) async => <FolderEntry>[
                    for (var i = 0; i < 24; i++)
                      FolderEntry(
                        name: 'Folder ${i.toString().padLeft(2, '0')}',
                        path: '$_internal/Folder $i',
                      ),
                  ],
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open-many')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Folder 00'), findsOneWidget);
      final choose = find.byKey(const ValueKey('android-folder-choose'));
      expect(tester.getRect(choose).bottom, lessThanOrEqualTo(844));
      expect(
        tester
            .getRect(find.byKey(const ValueKey('android-folder-browser')))
            .left,
        greaterThanOrEqualTo(0),
      );
    });
  });
}
