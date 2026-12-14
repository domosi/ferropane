import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ferropane/core/models.dart';
import 'package:ferropane/core/native_macos.dart';
import 'package:ferropane/core/quick_commands.dart';
import 'package:ferropane/core/session_store.dart';
import 'package:ferropane/core/theme_palette.dart';
import 'package:ferropane/main.dart';
import 'package:ferropane/state/commander_controller.dart';
import 'package:ferropane/ui/common/drag_drop_widgets.dart';
import 'package:ferropane/ui/common/open_with_overlays.dart';
import 'package:ferropane/ui/common/tree_depth_widgets.dart';

void main() {
  late Directory tempLeft;
  late Directory tempRight;
  String? lastClipboardText;
  List<String> mockPasteboardPaths = const [];
  bool mockPasteboardCut = false;
  final Map<String, String> mockKeychain = <String, String>{};
  String? lastOpenedAppTargetFile;

  const nativeChannel = MethodChannel('com.domosi.ferropane/native');

  setUp(() {
    SessionStore.disablePersistenceForTests = true;
    NativeMacosBridge.resetTestPasteboard();
    NativeMacosBridge.resetTestKeychain();
    lastClipboardText = null;
    mockPasteboardPaths = const [];
    mockPasteboardCut = false;
    mockKeychain.clear();
    lastOpenedAppTargetFile = null;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(nativeChannel, (call) async {
          final args = call.arguments as Map<dynamic, dynamic>? ?? const {};
          switch (call.method) {
            case 'copyFilesToPasteboard':
              mockPasteboardPaths = (args['paths'] as List<dynamic>? ?? const [])
                  .map((e) => e.toString())
                  .toList();
              mockPasteboardCut = args['isCut'] as bool? ?? false;
              return true;
            case 'readFilesFromPasteboard':
              return <String, dynamic>{
                'paths': mockPasteboardPaths,
                'isCut': mockPasteboardCut,
              };
            case 'clearPasteboardCutFlag':
              mockPasteboardPaths = const [];
              mockPasteboardCut = false;
              return true;
            case 'getOpenWithApps':
              return <Map<String, dynamic>>[
                {
                  'name': 'TextEdit',
                  'path': '/System/Applications/TextEdit.app',
                  'isDefault': true,
                },
              ];
            case 'openFileWithApp':
              lastOpenedAppTargetFile = args['path']?.toString();
              return true;
            case 'keychainSetSecret':
              final acct = args['account']?.toString() ?? '';
              final sec = args['secret']?.toString() ?? '';
              if (acct.isNotEmpty) {
                if (sec.isEmpty) {
                  mockKeychain.remove(acct);
                } else {
                  mockKeychain[acct] = sec;
                }
              }
              return true;
            case 'keychainGetSecret':
              final acct = args['account']?.toString() ?? '';
              return mockKeychain[acct];
            case 'keychainDeleteSecret':
              final acct = args['account']?.toString() ?? '';
              mockKeychain.remove(acct);
              return true;
            default:
              return true;
          }
        });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>;
            lastClipboardText = args['text']?.toString();
            return null;
          }
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': lastClipboardText};
          }
          return null;
        });

    tempLeft = Directory.systemTemp.createTempSync('tc_mac_left_');
    tempRight = Directory.systemTemp.createTempSync('tc_mac_right_');
    Directory('${tempLeft.path}/alpha_dir/sub_level').createSync(
      recursive: true,
    );
    File(
      '${tempLeft.path}/alpha_dir/nested.bin',
    ).writeAsBytesSync(List<int>.filled(2048, 0x41));
    File(
      '${tempLeft.path}/alpha_dir/sub_level/deep_note.dart',
    ).writeAsStringSync('void main() {}');
    File(
      '${tempLeft.path}/file2.txt',
    ).writeAsStringSync('Hello from Rust FFI 2');
    File(
      '${tempLeft.path}/file10.txt',
    ).writeAsStringSync('Hello from Rust FFI 10');
    File('${tempRight.path}/target_note.md').writeAsStringSync('# Right Pane');
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(nativeChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    if (tempLeft.existsSync()) tempLeft.deleteSync(recursive: true);
    if (tempRight.existsSync()) tempRight.deleteSync(recursive: true);
  });

  testWidgets(
    'Boots macOS Desktop UI via Rust FFI, tests TC hotkeys/Lister/Copy, and switches to Material 3 UI',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));

      final initialSession = SessionData(
        uiFramework: UiFrameworkMode.macos,
        leftTabs: [tempLeft.path],
        activeLeftTab: 0,
        rightTabs: [tempRight.path],
        activeRightTab: 0,
        showHidden: false,
      );

      await tester.pumpWidget(
        TcRootBootstrapper(initialSession: initialSession),
      );
      await tester.pumpAndSettle();

      // 1. Verify macOS Desktop UI is mounted
      expect(find.byType(CupertinoApp), findsOneWidget);
      expect(find.byType(MaterialApp), findsNothing);

      // 2. Verify Rust FFI populated both panes with natural sorting
      expect(find.text('alpha_dir'), findsOneWidget);
      expect(find.text('file2.txt', findRichText: true), findsOneWidget);
      expect(find.text('file10.txt', findRichText: true), findsOneWidget);
      expect(find.text('target_note.md', findRichText: true), findsOneWidget);

      // 3. Move cursor down to [alpha_dir] and press Space to select & calculate dir size
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.text('2.0 KB'), findsWidgets);

      // 4. Move cursor to file2.txt and press F3 to open mmap Lister
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f3);
      await tester.pumpAndSettle();
      expect(find.textContaining('Hello from Rust FFI 2'), findsOneWidget);

      // Switch Lister to Hex mode ('3') and verify hex bytes
      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.pumpAndSettle();
      expect(find.textContaining('48 65 6C 6C 6F'), findsOneWidget);

      // Close Lister with Escape
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // 4b. Press F4 on file2.txt to open the "Open With..." numbered palette
      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await tester.pumpAndSettle();
      expect(find.textContaining('Open "file2.txt" With…'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // 5. Open F7 Mkdir dialog and press Enter to confirm primary button
      await tester.sendKeyEvent(LogicalKeyboardKey.f7);
      await tester.pumpAndSettle();
      expect(find.textContaining('F7 — Create New Folder'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(Directory('${tempLeft.path}/NewFolder').existsSync(), isTrue);

      // 5b. Click "Compare" in the top menu bar to open Folder Deep Compare
      await tester.tap(find.text('Compare'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Folder Deep Compare & Synchronize'),
        findsOneWidget,
      );
      expect(find.textContaining('→ Only Left (7)'), findsOneWidget);
      expect(find.textContaining('← Only Right (1)'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // 6. Open UI dropdown picker and select Material 3 UI
      await tester.tap(find.text('macOS UI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Material 3'));
      await tester.pumpAndSettle();

      expect(find.byType(MaterialApp), findsOneWidget);
      expect(find.byType(CupertinoApp), findsNothing);
      expect(find.text('alpha_dir'), findsOneWidget);
      expect(find.text('file2.txt', findRichText: true), findsOneWidget);
      expect(find.text('target_note.md', findRichText: true), findsOneWidget);
    },
  );

  testWidgets(
    'Tests X-Level Child Directory Tree, Copy/Paste suite, Default Apps modal, Themes, and Non-Clipped Context Menu',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 720));

      final controller = CommanderController(
        initialSession: SessionData(
          uiFramework: UiFrameworkMode.macos,
          themeId: TcThemeId.tokyoNight,
          leftTabs: [tempLeft.path],
          activeLeftTab: 0,
          rightTabs: [tempRight.path],
          activeRightTab: 0,
          showHidden: false,
        ),
        onUiFrameworkChanged: (_) {},
      );

      await tester.pumpWidget(
        TcRootBootstrapper(
          initialSession: SessionData(
            uiFramework: UiFrameworkMode.macos,
            themeId: TcThemeId.tokyoNight,
            leftTabs: [tempLeft.path],
            activeLeftTab: 0,
            rightTabs: [tempRight.path],
            activeRightTab: 0,
            showHidden: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Expand Left Pane to Level 2 (L2) via Path Bar TreeDepthSelector
      expect(find.text('deep_note.dart', findRichText: true), findsNothing);
      await tester.tap(find.text('L2').first);
      await tester.pumpAndSettle();

      expect(find.text('sub_level', findRichText: true), findsOneWidget);
      expect(find.text('deep_note.dart', findRichText: true), findsOneWidget);

      // 2. Verify controller copy operations (Name, Relative Path, Full Path, File Content, File Copy/Paste)
      controller.setTreeDepth(2, side: PaneSide.left);
      // Locate deep_note.dart in expanded tree
      int deepRow = -1;
      for (int i = 0; i < controller.leftTab.summary.totalRows; i++) {
        final r = controller.getRow(controller.leftTab, i);
        if (r?.name == 'deep_note.dart') {
          deepRow = i;
          break;
        }
      }
      expect(deepRow, greaterThan(0));
      controller.setCursor(PaneSide.left, deepRow);

      await controller.copyNamesToClipboard();
      expect(lastClipboardText, 'deep_note.dart');

      await controller.copyRelativePathsToClipboard();
      expect(lastClipboardText, 'alpha_dir/sub_level/deep_note.dart');

      await controller.copyFullPathsToClipboard();
      expect(
        lastClipboardText,
        contains('/alpha_dir/sub_level/deep_note.dart'),
      );

      await controller.copyFileContentToClipboard();
      expect(lastClipboardText, 'void main() {}');

      // Copy file to pasteboard and paste into Right Pane
      await controller.copyItemsToClipboard(isCut: false);
      controller.setActiveSide(PaneSide.right);
      await controller.pasteFromClipboard();
      expect(File('${tempRight.path}/deep_note.dart').existsSync(), isTrue);

      // 3. Verify Separate Default Open vs Default Edit Apps persistence
      controller.setExtensionDefaultApp(
        '.sh',
        openApp: '/System/Applications/Utilities/Terminal.app',
        editApp: '/System/Applications/TextEdit.app',
      );
      expect(
        controller.defaultOpenAppsByExt['sh'],
        '/System/Applications/Utilities/Terminal.app',
      );
      expect(
        controller.defaultEditAppsByExt['sh'],
        '/System/Applications/TextEdit.app',
      );

      // Open Default Apps modal from toolbar
      await tester.ensureVisible(find.text('Apps'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apps'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Default Apps — Open (Enter) vs. Edit (F4)'),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // 4. Verify Right-Click Context Menu NEVER clips when opened near bottom/right edges
      // Resize to minimum compact window height (960x580) to stress-test menu clamping
      await tester.binding.setSurfaceSize(const Size(960, 580));
      await tester.pumpAndSettle();

      final fileFinder = find.text('file2.txt', findRichText: true);
      expect(fileFinder, findsOneWidget);
      // Right-click using secondary button
      final fileCenter = tester.getCenter(fileFinder);
      final gesture = await tester.startGesture(
        fileCenter,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('Copy Name'), findsOneWidget);
      final overlayFinder = find.byType(FileRowContextMenuOverlay);
      expect(overlayFinder, findsOneWidget);

      // Find the menu box inside FileRowContextMenuOverlay and verify its bounds stay within [8, 952] x [8, 572]
      final copyRect = tester.getRect(find.text('Copy Name'));
      expect(copyRect.bottom, lessThanOrEqualTo(580.0));
      expect(copyRect.top, greaterThanOrEqualTo(8.0));

      // Also verify in Material 3 UI mode that right-clicking near bottom edge stays inside viewport
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.tap(find.text('macOS UI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Material 3'));
      await tester.pumpAndSettle();

      final m3FileCenter = tester.getCenter(
        find.text('file2.txt', findRichText: true).first,
      );
      final m3Gesture = await tester.startGesture(
        m3FileCenter,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await m3Gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('Copy Name'), findsOneWidget);
      final copyNameRect = tester.getRect(find.text('Copy Name'));
      expect(copyNameRect.bottom, lessThanOrEqualTo(580.0));
      expect(copyNameRect.right, lessThanOrEqualTo(960.0));
    },
  );

  testWidgets(
    'Tests Drag-and-Drop: Pane-to-Pane Move & Option-Copy, Subfolder & Tab Drop, Self-Drop Guard, Multi-Select, and AppKit External Drag Protocol',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1380, 840));

      final tab2Dir = Directory.systemTemp.createTempSync('tc_mac_tab2_');
      final externalSourceDir = Directory.systemTemp.createTempSync(
        'tc_mac_ext_',
      );
      addTearDown(() {
        if (tab2Dir.existsSync()) tab2Dir.deleteSync(recursive: true);
        if (externalSourceDir.existsSync()) {
          externalSourceDir.deleteSync(recursive: true);
        }
      });

      File('${tempLeft.path}/batch_a.txt').writeAsStringSync('Batch A');
      File('${tempLeft.path}/batch_b.txt').writeAsStringSync('Batch B');
      final externalFile = File('${externalSourceDir.path}/from_finder.txt')
        ..writeAsStringSync('Dropped from Finder');

      await tester.pumpWidget(
        TcRootBootstrapper(
          initialSession: SessionData(
            uiFramework: UiFrameworkMode.macos,
            leftTabs: [tempLeft.path],
            activeLeftTab: 0,
            rightTabs: [tempRight.path, tab2Dir.path],
            activeRightTab: 0,
            showHidden: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Drag file2.txt from Left Pane to Right Pane (same volume -> Move by default)
      final file2Pos = tester.getCenter(
        find.text('file2.txt', findRichText: true),
      );
      final rightPaneTargetPos = tester.getCenter(
        find.text('target_note.md', findRichText: true),
      );

      final moveDrag = await tester.startGesture(
        file2Pos,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await moveDrag.moveBy(const Offset(20, 0));
      await tester.pump();
      await moveDrag.moveTo(rightPaneTargetPos);
      await tester.pump();

      // Live drop banner should preview Move into Right Pane
      expect(find.textContaining('➜ Move "file2.txt"'), findsOneWidget);

      await moveDrag.up();
      await tester.pumpAndSettle();

      expect(File('${tempLeft.path}/file2.txt').existsSync(), isFalse);
      expect(File('${tempRight.path}/file2.txt').existsSync(), isTrue);

      // 2. Option-drag (⌥ Alt) file10.txt from Left Pane to Right Pane -> Copy
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();

      final file10Pos = tester.getCenter(
        find.text('file10.txt', findRichText: true),
      );
      final copyDrag = await tester.startGesture(
        file10Pos,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await copyDrag.moveBy(const Offset(20, 0));
      await tester.pump();
      await copyDrag.moveTo(rightPaneTargetPos);
      await tester.pump();

      expect(find.textContaining('＋ Copy "file10.txt"'), findsOneWidget);

      await copyDrag.up();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();

      expect(File('${tempLeft.path}/file10.txt').existsSync(), isTrue);
      expect(File('${tempRight.path}/file10.txt').existsSync(), isTrue);

      // 3. Expand L1 tree in Left Pane and verify dragging alpha_dir into its own subfolder sub_level is blocked
      await tester.tap(find.text('L1').first);
      await tester.pumpAndSettle();

      final alphaPos = tester.getCenter(
        find.text('alpha_dir', findRichText: true),
      );
      final subLevelPos = tester.getCenter(
        find.text('sub_level', findRichText: true),
      );

      final selfDrag = await tester.startGesture(
        alphaPos,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await selfDrag.moveBy(const Offset(0, 12));
      await tester.pump();
      await selfDrag.moveTo(subLevelPos);
      await tester.pump();

      expect(
        find.textContaining('Cannot drop folder "alpha_dir" into itself'),
        findsOneWidget,
      );

      await selfDrag.up();
      await tester.pumpAndSettle();
      expect(
        Directory('${tempLeft.path}/alpha_dir/sub_level/alpha_dir').existsSync(),
        isFalse,
      );

      // Reset Left Pane back to flat depth-0 view
      await tester.tap(
        find.descendant(
          of: find.byType(TreeDepthSelector).first,
          matching: find.text('0'),
        ),
      );
      await tester.pumpAndSettle();

      // 4. Drag file10.txt onto subfolder row alpha_dir within Left Pane -> Moves into alpha_dir
      final file10LeftPos = tester.getCenter(
        find.text('file10.txt', findRichText: true).first,
      );
      final alphaRowPos = tester.getCenter(
        find.text('alpha_dir', findRichText: true).first,
      );

      final folderDrop = await tester.startGesture(
        file10LeftPos,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await folderDrop.moveBy(const Offset(0, -14));
      await tester.pump();
      await folderDrop.moveTo(alphaRowPos);
      await tester.pump();
      expect(find.text('➜ Move here'), findsOneWidget);

      await folderDrop.up();
      await tester.pumpAndSettle();
      expect(File('${tempLeft.path}/file10.txt').existsSync(), isFalse);
      expect(
        File('${tempLeft.path}/alpha_dir/file10.txt').existsSync(),
        isTrue,
      );

      // 5. Select multiple items (batch_a.txt & batch_b.txt) and drag them directly onto inactive Tab 2 in Right Pane
      final batchAPos = tester.getCenter(
        find.text('batch_a.txt', findRichText: true).first,
      );
      await tester.tapAt(batchAPos);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.insert);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.insert);
      await tester.pumpAndSettle();

      final tab2Segment = tab2Dir.path.split('/').where((s) => s.isNotEmpty).last;
      final tab2Pos = tester.getCenter(find.text(tab2Segment).first);

      final batchTabDrag = await tester.startGesture(
        batchAPos,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await batchTabDrag.moveBy(const Offset(25, 0));
      await tester.pump();
      await batchTabDrag.moveTo(tab2Pos);
      await tester.pump();
      expect(find.textContaining('➜ Move 2 items → Tab 2'), findsOneWidget);

      await batchTabDrag.up();
      await tester.pumpAndSettle();

      expect(File('${tab2Dir.path}/batch_a.txt').existsSync(), isTrue);
      expect(File('${tab2Dir.path}/batch_b.txt').existsSync(), isTrue);

      // 6. Switch to Material 3 UI and test Native AppKit Drag-Out (to external app) & Drag-In (from Finder)
      await tester.tap(find.text('macOS UI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Material 3'));
      await tester.pumpAndSettle();

      List<String> nativeStartedDragPaths = const [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nativeChannel, (call) async {
            final args = call.arguments as Map<dynamic, dynamic>? ?? const {};
            if (call.method == 'startFileDrag') {
              nativeStartedDragPaths =
                  (args['paths'] as List<dynamic>? ?? const [])
                      .map((e) => e.toString())
                      .toList();
              return 'native_drag_started';
            }
            return true;
          });

      // 6a. Dragging target_note.md out of FerroPane triggers AppKit startFileDrag with exact file path
      final targetNotePos = tester.getCenter(
        find.text('target_note.md', findRichText: true).first,
      );
      final outDrag = await tester.startGesture(
        targetNotePos,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await outDrag.moveBy(const Offset(30, 15));
      await tester.pumpAndSettle();
      await outDrag.up();

      expect(nativeStartedDragPaths, hasLength(1));
      expect(nativeStartedDragPaths.first, endsWith('/target_note.md'));

      // Simulate external app (e.g. Finder) moving target_note.md out and AppKit firing dragSessionEnded
      File('${tempRight.path}/target_note.md').deleteSync();
      await NativeMacosBridge.handleIncomingNativeCall(
        MethodCall('dragSessionEnded', <String, dynamic>{
          'operation': 'move',
          'paths': nativeStartedDragPaths,
          'droppedInsideApp': false,
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('target_note.md', findRichText: true), findsNothing);
      expect(
        find.textContaining('Moved "target_note.md" to external application'),
        findsOneWidget,
      );

      // 6b. Simulate incoming AppKit NSDraggingDestination hover & drop from Finder into Left Pane
      final leftAlphaPos = tester.getCenter(
        find.text('alpha_dir', findRichText: true).first,
      );
      final hoverOp = await NativeMacosBridge.handleIncomingNativeCall(
        MethodCall('dragUpdated', <String, dynamic>{
          'x': leftAlphaPos.dx,
          'y': leftAlphaPos.dy,
          'paths': <String>[externalFile.path],
          'alt': true,
          'meta': false,
          'isInternal': false,
          'allSourcesWritable': true,
        }),
      );
      await tester.pump();
      expect(hoverOp, 'copy');

      await NativeMacosBridge.handleIncomingNativeCall(
        MethodCall('performDrop', <String, dynamic>{
          'x': leftAlphaPos.dx,
          'y': leftAlphaPos.dy,
          'paths': <String>[externalFile.path],
          'alt': true,
          'meta': false,
          'isInternal': false,
          'allSourcesWritable': true,
        }),
      );
      await tester.pumpAndSettle();

      expect(externalFile.existsSync(), isTrue);
      expect(
        File('${tempLeft.path}/alpha_dir/from_finder.txt').existsSync(),
        isTrue,
      );
    },
  );

  testWidgets(
    'Tests Multi-File & Multi-Folder Selection: Cmd+Click, Shift+Click Range & Shrink, Shift+Arrows, Invert (*), Pattern (+/-), Right-Button Sweep, and Context Menu Safety',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1380, 840));

      Directory('${tempLeft.path}/beta_dir').createSync(recursive: true);
      File('${tempLeft.path}/script.sh').writeAsStringSync('#!/bin/zsh');

      await tester.pumpWidget(
        TcRootBootstrapper(
          initialSession: SessionData(
            uiFramework: UiFrameworkMode.macos,
            leftTabs: [tempLeft.path],
            activeLeftTab: 0,
            rightTabs: [tempRight.path],
            activeRightTab: 0,
            showHidden: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Left Pane sorted order (dirs first, natural sort):
      // 0: "..", 1: "alpha_dir", 2: "beta_dir", 3: "file2.txt", 4: "file10.txt", 5: "script.sh"
      final alphaPos = tester.getCenter(
        find.text('alpha_dir', findRichText: true).first,
      );
      final betaPos = tester.getCenter(
        find.text('beta_dir', findRichText: true).first,
      );
      final file2Pos = tester.getCenter(
        find.text('file2.txt', findRichText: true).first,
      );
      final file10Pos = tester.getCenter(
        find.text('file10.txt', findRichText: true).first,
      );
      final scriptPos = tester.getCenter(
        find.text('script.sh', findRichText: true).first,
      );

      // 1. Plain click folder alpha_dir, then Cmd+Click file2.txt and Cmd+Click script.sh
      //    -> promotes alpha_dir AND selects file2.txt + script.sh (2 files, 1 folder)
      await tester.tapAt(alphaPos);
      await tester.pump(const Duration(milliseconds: 400));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.tapAt(file2Pos);
      await tester.pump();
      await tester.tapAt(scriptPos);
      await tester.pump();

      expect(
        find.textContaining('in 2 file(s), 1 folder(s)'),
        findsOneWidget,
      );
      expect(find.byType(SelectionCheckBadge), findsNWidgets(3));

      // Cmd+Click file2.txt again -> unselects file2.txt, leaving alpha_dir + script.sh
      await tester.tapAt(file2Pos);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(
        find.textContaining('in 1 file(s), 1 folder(s)'),
        findsOneWidget,
      );

      // 2. Plain left-click on unselected beta_dir clears previous selection
      await tester.tapAt(betaPos);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SelectionCheckBadge), findsNothing);

      // 3. Shift+Click range from beta_dir (row 2) down to script.sh (row 5) -> 1 folder + 3 files
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tapAt(scriptPos);
      await tester.pump();
      expect(
        find.textContaining('in 3 file(s), 1 folder(s)'),
        findsOneWidget,
      );

      // Shift+Click file2.txt (row 3) shrinks range back to [beta_dir, file2.txt] -> 1 folder + 1 file
      await tester.tapAt(file2Pos);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(
        find.textContaining('in 1 file(s), 1 folder(s)'),
        findsOneWidget,
      );

      // 4. Footer "✕ Clear" pill clears selection in 1 click
      await tester.tap(find.text('✕ Clear'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionCheckBadge), findsNothing);

      // 5. Keyboard Shift+Down twice then Shift+Up once expands and contracts cleanly
      await tester.tapAt(alphaPos);
      await tester.pump(const Duration(milliseconds: 400));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // alpha_dir..beta_dir (2 dirs)
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // alpha_dir..file2.txt (2 dirs, 1 file)
      await tester.pump();
      expect(
        find.textContaining('in 1 file(s), 2 folder(s)'),
        findsOneWidget,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // shrinks to alpha_dir..beta_dir (0 files, 2 dirs)
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(
        find.textContaining('in 0 file(s), 2 folder(s)'),
        findsOneWidget,
      );

      // 6. Invert selection (*) inverts BOTH folders and files -> 3 files, 0 folders selected!
      await tester.sendKeyEvent(LogicalKeyboardKey.numpadMultiply);
      await tester.pump();
      expect(
        find.textContaining('in 3 file(s), 0 folder(s)'),
        findsOneWidget,
      );

      // 7. Select by Pattern (+) with multi-mask "*.sh; *beta*" and Unselect by Pattern (-) "*.sh"
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA); // Cmd+Shift+A clears all
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(find.byType(SelectionCheckBadge), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Select Files & Folders by Pattern (+)'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byType(CupertinoTextField).first,
        '*.sh; *beta*',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('in 1 file(s), 1 folder(s)'),
        findsOneWidget,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.numpadSubtract);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Unselect Files & Folders by Pattern (-)'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(CupertinoTextField).first, '*.sh');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('in 0 file(s), 1 folder(s)'),
        findsOneWidget,
      );

      // 8. Total Commander Right-Button Drag Sweep across alpha_dir -> file10.txt
      await tester.tap(find.text('✕ Clear'));
      await tester.pumpAndSettle();

      final sweep = await tester.startGesture(
        alphaPos,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await sweep.moveBy(const Offset(0, 12));
      await tester.pump();
      await sweep.moveTo(file10Pos);
      await tester.pump();
      await sweep.up();
      await tester.pumpAndSettle();

      // Context menu must NOT open on a right-drag sweep, and rows 1..4 (2 dirs, 2 files) are selected
      expect(find.byType(FileRowContextMenuOverlay), findsOneWidget);
      expect(find.text('Move to Trash…'), findsNothing);
      expect(
        find.textContaining('in 2 file(s), 2 folder(s)'),
        findsOneWidget,
      );

      // 9. Right-clicking on an ALREADY-selected row opens Multi-Selection Context Menu ("★ 4 Selected")
      final multiMenuClick = await tester.startGesture(
        betaPos,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await multiMenuClick.up();
      await tester.pumpAndSettle();
      expect(find.textContaining('★ 4 Selected (2F, 2D)'), findsOneWidget);
      expect(find.text('📋 Copy 4 Selected Items'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Right-clicking on UNSELECTED script.sh clears old selection and targets ONLY script.sh
      final singleMenuClick = await tester.startGesture(
        scriptPos,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await singleMenuClick.up();
      await tester.pumpAndSettle();
      expect(find.byType(SelectionCheckBadge), findsNothing);
      expect(find.text('📋 Copy File / Folder'), findsOneWidget);
    },
  );

  testWidgets(
    'Tests All 12 Total Commander Parity Upgrades: Conflict Modal, Shift+F4, Ext Sort & Selection Memory, Lister Search, Feed to Listbox, Quick View, Content Diff, Pack/Unpack, Branch View, Command Bar, Attributes & Checksums',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 920));

      // Create a colliding filename in Left Pane vs Right Pane to test overwrite protection & content diff
      File('${tempLeft.path}/target_note.md').writeAsStringSync('Left Modified Content\nLine 2');

      late CommanderController exposedCtrl;
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            return TcRootBootstrapper(
              initialSession: SessionData(
                uiFramework: UiFrameworkMode.macos,
                leftTabs: [tempLeft.path],
                activeLeftTab: 0,
                rightTabs: [tempRight.path],
                activeRightTab: 0,
                showHidden: false,
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      // Grab controller from MacosDialogOverlay
      exposedCtrl = tester
          .widget<FileRowContextMenuOverlay>(
            find.byType(FileRowContextMenuOverlay),
          )
          .controller;

      // 1. Overwrite Conflict Protection on F5 Copy (Skip & Auto-Rename)
      final leftNotePos = tester.getCenter(
        find.text('target_note.md', findRichText: true).first,
      );
      await tester.tapAt(leftNotePos);
      await tester.pump(const Duration(milliseconds: 360));

      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Overwrite Confirmation — 1 Existing Target(s)'),
        findsOneWidget,
      );
      // Press '2' to Skip Existing -> Right Pane file must remain untouched
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.pumpAndSettle();
      expect(
        File('${tempRight.path}/target_note.md').readAsStringSync(),
        '# Right Pane',
      );

      // Copy again and choose '4' (Auto-Rename) -> creates "target_note copy.md"
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
      await tester.pumpAndSettle();
      expect(
        File('${tempRight.path}/target_note copy.md').existsSync(),
        isTrue,
      );

      // 2. Compare Files by Content (Diff toolbar button)
      await tester.ensureVisible(find.text('Diff'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Diff'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Compare Files by Content — 1 diff block(s)'),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // 3. Create New Empty File (Shift+F4)
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Shift+F4 — Create & Edit New File'),
        findsOneWidget,
      );
      exposedCtrl.dialogTextController.text = 'fresh_dir/hello_new.txt';
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        File('${tempLeft.path}/fresh_dir/hello_new.txt').existsSync(),
        isTrue,
      );

      // 4. Selection: Same Extension (Alt+=), Save/Restore Selection (NumpadDivide), Ext Column Sort, & All Folder Sizes
      final file2Pos = tester.getCenter(
        find.text('file2.txt', findRichText: true).first,
      );
      await tester.tapAt(file2Pos);
      await tester.pump(const Duration(milliseconds: 360));

      exposedCtrl.selectSameExtension(select: true);
      await tester.pumpAndSettle();
      expect(exposedCtrl.leftTab.summary.selectedFiles, 2); // file2.txt & file10.txt

      // Clear selection (snapshots into savedSelectionPaths) then restore with NumpadDivide
      exposedCtrl.selectAll(false);
      await tester.pumpAndSettle();
      expect(exposedCtrl.leftTab.summary.selectedFiles, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.numpadDivide);
      await tester.pumpAndSettle();
      expect(exposedCtrl.leftTab.summary.selectedFiles, 2);
      exposedCtrl.selectAll(false);
      await tester.pumpAndSettle();

      // Click 'Ext' column header to sort by extension
      await tester.tap(find.text('Ext').first);
      await tester.pumpAndSettle();
      expect(exposedCtrl.leftTab.summary.sortField, SortField.extension);

      // Calculate all folder sizes
      exposedCtrl.calculateAllFolderSizes();
      await tester.pumpAndSettle();

      // 5. Built-in Lister (F3) + In-File Search (F7)
      await tester.tapAt(
        tester.getCenter(find.text('file10.txt', findRichText: true).first),
      );
      await tester.pump(const Duration(milliseconds: 360));
      await tester.sendKeyEvent(LogicalKeyboardKey.f3);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.f7);
      await tester.pumpAndSettle();
      exposedCtrl.listerSearchController.text = 'FFI 10';
      exposedCtrl.runListerSearch(forward: true, fromCurrentOffset: true);
      await tester.pumpAndSettle();
      expect(find.textContaining('Match @ byte'), findsOneWidget);
      exposedCtrl.closeDialog();
      await tester.pumpAndSettle();

      // 6. Find Files (Search) + Feed to Listbox
      await tester.ensureVisible(find.text('Search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      exposedCtrl.searchNameController.text = '*.txt';
      exposedCtrl.runFileSearch();
      await tester.pumpAndSettle();
      await tester.tap(find.text('📋 Feed to Listbox (⌘↵)'));
      await tester.pumpAndSettle();
      expect(exposedCtrl.leftTab.summary.isVirtualFeed, isTrue);
      // Exit virtual Search Listbox via navigateUp (Backspace)
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(exposedCtrl.leftTab.summary.isVirtualFeed, isFalse);

      // 7. Quick View Panel (Ctrl+Q)
      await tester.ensureVisible(find.text('QuickView'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('QuickView'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Quick View —'), findsOneWidget);
      await tester.tap(find.text('QuickView'));
      await tester.pumpAndSettle();

      // 8. Flat Branch View (Ctrl+B / Branch pill)
      await tester.tap(find.text('Branch').first);
      await tester.pumpAndSettle();
      expect(exposedCtrl.leftTab.summary.branchView, isTrue);
      expect(
        find.textContaining('deep_note', findRichText: true),
        findsWidgets,
      );
      await tester.tap(find.text('Branch').first);
      await tester.pumpAndSettle();
      expect(exposedCtrl.leftTab.summary.branchView, isFalse);

      // 9. Archive Packing (Alt+F5) & Unpacking (Alt+F9)
      await tester.tapAt(
        tester.getCenter(find.text('file2.txt', findRichText: true).first),
      );
      await tester.pump(const Duration(milliseconds: 360));
      exposedCtrl.openPackArchiveDialog();
      await tester.pumpAndSettle();
      expect(find.textContaining('Pack 1 Selected Item(s)'), findsOneWidget);
      final packedZipPath = '${tempRight.path}/packed_test.zip';
      exposedCtrl.executePackArchive(packedZipPath);
      await tester.pumpAndSettle();
      expect(File(packedZipPath).existsSync(), isTrue);

      final unpackTargetDir = '${tempRight.path}/unpacked_out';
      exposedCtrl.setActiveSide(PaneSide.right);
      await tester.pumpAndSettle();
      for (int i = 0; i < exposedCtrl.rightTab.summary.totalRows; i++) {
        if (exposedCtrl.getRow(exposedCtrl.rightTab, i)?.name ==
            'packed_test.zip') {
          exposedCtrl.setCursor(PaneSide.right, i);
          break;
        }
      }
      exposedCtrl.unpackEachToSubfolder = false;
      exposedCtrl.executeUnpackArchive(unpackTargetDir);
      await tester.pumpAndSettle();
      expect(File('$unpackTargetDir/file2.txt').existsSync(), isTrue);

      // 10. Bottom Command-Line Prompt execution
      exposedCtrl.setActiveSide(PaneSide.left);
      await tester.runAsync(() async {
        await exposedCtrl.executeBottomCommand(
          'printf "cmd_payload" > prompt_created.txt',
        );
      });
      await tester.pumpAndSettle();
      final promptFile = File('${tempLeft.path}/prompt_created.txt');
      expect(promptFile.existsSync(), isTrue);
      expect(promptFile.readAsStringSync(), 'cmd_payload');
      exposedCtrl.dismissCommandOutput();
      await tester.pumpAndSettle();

      // 11. Permissions / Attributes (chmod 755) & Checksums Compute + Verify (.sha256)
      for (int i = 0; i < exposedCtrl.leftTab.summary.totalRows; i++) {
        if (exposedCtrl.getRow(exposedCtrl.leftTab, i)?.name ==
            'prompt_created.txt') {
          exposedCtrl.setCursor(PaneSide.left, i);
          break;
        }
      }
      exposedCtrl.openAttributesModal();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Permissions & Attributes — prompt_created.txt'),
        findsOneWidget,
      );
      exposedCtrl.setAttrOctalInput('755');
      exposedCtrl.applyAttributesChanges();
      await tester.pumpAndSettle();
      final updatedStat = promptFile.statSync();
      expect(updatedStat.mode & 0x49, isNonZero); // +x bits set

      exposedCtrl.openChecksumModal();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Checksums (CRC32 • MD5 • SHA-1 • SHA-256)'),
        findsOneWidget,
      );
      exposedCtrl.saveChecksumManifestFile('sha256');
      exposedCtrl.closeDialog();
      await tester.pumpAndSettle();

      final shaFile = File('${tempLeft.path}/prompt_created.txt.sha256');
      expect(shaFile.existsSync(), isTrue);
      exposedCtrl.openChecksumModal(manifestToVerify: shaFile.path);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Verify Checksum File — 1 OK, 0 Mismatch'),
        findsOneWidget,
      );
      exposedCtrl.closeDialog();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'Tests Remote VFS (Loopback WebDAV Server, Keychain Secret Isolation, Async Load, F5 Upload/Download, F7 MkDir, F3 Lister, F4 Auto-Upload) and Dual-Pane Hotlist Workspace Pairs',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 920));

      // Spawn a real loopback WebDAV server on a background OS Isolate so curl I/O never blocks on FakeAsync
      final readyPort = ReceivePort();
      late Isolate serverIsolate;
      late int davPort;
      late SendPort stopPort;

      await tester.runAsync(() async {
        serverIsolate = await Isolate.spawn(
          _loopbackWebDavIsolateMain,
          readyPort.sendPort,
        );
        final msg = await readyPort.first as List<dynamic>;
        davPort = msg[0] as int;
        stopPort = msg[1] as SendPort;
      });
      readyPort.close();

      try {
        await tester.pumpWidget(
          TcRootBootstrapper(
            initialSession: SessionData(
              uiFramework: UiFrameworkMode.macos,
              leftTabs: [tempLeft.path],
              activeLeftTab: 0,
              rightTabs: [tempRight.path],
              activeRightTab: 0,
              showHidden: false,
              defaultGlobalEditor: '/System/Applications/TextEdit.app',
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ctrl = tester
            .widget<FileRowContextMenuOverlay>(
              find.byType(FileRowContextMenuOverlay),
            )
            .controller;

        // 1. Open Remote VFS Connection Manager via toolbar Remote button
        await tester.ensureVisible(find.text('Remote'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remote'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Remote VFS Connections (SFTP / FTP / SMB / S3 / WebDAV)'),
          findsOneWidget,
        );

        // Save WebDAV profile with Keychain secret & verify zero plaintext secret leakage in SessionData JSON
        final davProfile = VfsProfileModel(
          id: 'loopback-dav',
          name: 'Loopback WebDAV',
          protocol: 'webdav',
          host: '127.0.0.1',
          port: davPort,
          username: 'ferro_user',
          initialPath: '/',
        );
        await ctrl.saveVfsProfile(
          davProfile,
          secret: 'super_secret_keychain_only_99',
        );
        expect(
          mockKeychain['loopback-dav'],
          'super_secret_keychain_only_99',
        );

        final serializedSession = jsonEncode(
          SessionData(
            uiFramework: ctrl.uiFramework,
            leftTabs: [tempLeft.path],
            activeLeftTab: 0,
            rightTabs: [davProfile.rootUri],
            activeRightTab: 0,
            showHidden: false,
            vfsProfiles: ctrl.vfsProfiles,
            hotlistBookmarks: ctrl.hotlistBookmarks,
          ).toJson(),
        );
        expect(serializedSession.contains('loopback-dav'), isTrue);
        expect(
          serializedSession.contains('super_secret_keychain_only_99'),
          isFalse,
        );

        // 2. Connect Right Pane asynchronously to `webdav://loopback-dav/`
        await ctrl.connectVfsProfile(davProfile, side: PaneSide.right);
        await tester.pump();
        // Give real OS curl worker thread ~120ms to complete PROPFIND, then pump timer ticks
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 140)),
        );
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pumpAndSettle();

        expect(ctrl.rightTab.summary.currentPath, 'webdav://loopback-dav/');
        expect(find.text('⏏ Disconnect'), findsOneWidget);
        expect(
          find.text('server_readme.md', findRichText: true),
          findsOneWidget,
        );
        expect(
          find.text('remote_docs', findRichText: true),
          findsOneWidget,
        );

        // 3. F5 Upload local `file2.txt` (Left Pane) -> Remote WebDAV (Right Pane)
        ctrl.setActiveSide(PaneSide.left);
        for (int i = 0; i < ctrl.leftTab.summary.totalRows; i++) {
          if (ctrl.getRow(ctrl.leftTab, i)?.name == 'file2.txt') {
            ctrl.setCursor(PaneSide.left, i);
            break;
          }
        }
        await tester.runAsync(() async {
          ctrl.executeCopy('webdav://loopback-dav/');
        });
        await tester.pumpAndSettle();
        // Verify uploaded `file2.txt` now appears in the Remote Right Pane
        bool foundUploaded = false;
        for (int i = 0; i < ctrl.rightTab.summary.totalRows; i++) {
          if (ctrl.getRow(ctrl.rightTab, i)?.name == 'file2.txt') {
            foundUploaded = true;
            break;
          }
        }
        expect(foundUploaded, isTrue);

        // 4. F5 Download remote `server_readme.md` (Right Pane) -> Local Left Pane
        ctrl.setActiveSide(PaneSide.right);
        for (int i = 0; i < ctrl.rightTab.summary.totalRows; i++) {
          if (ctrl.getRow(ctrl.rightTab, i)?.name == 'server_readme.md') {
            ctrl.setCursor(PaneSide.right, i);
            break;
          }
        }
        await tester.runAsync(() async {
          ctrl.executeCopy(tempLeft.path);
        });
        await tester.pumpAndSettle();
        final downloadedLocal = File('${tempLeft.path}/server_readme.md');
        expect(downloadedLocal.existsSync(), isTrue);
        expect(downloadedLocal.readAsStringSync(), 'Initial Remote Markdown v1');

        // 5. F7 MkDir on Remote VFS (`MKCOL`) + F3 Lister on Remote File
        await tester.runAsync(() async {
          ctrl.executeMkdir('remote_created_folder');
        });
        await tester.pumpAndSettle();
        expect(
          find.text('remote_created_folder', findRichText: true),
          findsOneWidget,
        );

        for (int i = 0; i < ctrl.rightTab.summary.totalRows; i++) {
          if (ctrl.getRow(ctrl.rightTab, i)?.name == 'server_readme.md') {
            ctrl.setCursor(PaneSide.right, i);
            break;
          }
        }
        await tester.runAsync(() async {
          ctrl.openLister();
        });
        await tester.pumpAndSettle();
        expect(ctrl.activeDialog, ActiveDialog.lister);
        expect(
          ctrl.listerSlice?.content.contains('Initial Remote Markdown v1'),
          isTrue,
        );
        ctrl.closeDialog();
        await tester.pumpAndSettle();

        // 6. F4 Edit on Remote File + Auto-Upload on Local Save
        await tester.runAsync(() async {
          await ctrl.triggerSmartF4();
        });
        await tester.pumpAndSettle();
        expect(lastOpenedAppTargetFile, isNotNull);
        expect(ctrl.hasActiveRemoteEditSessions, isTrue);

        // Simulate external editor saving modified contents to the staged file
        File(lastOpenedAppTargetFile!).writeAsStringSync(
          'Edited Remote Markdown v2 — Saved via F4 Auto-Upload!',
        );
        int uploadedCount = 0;
        await tester.runAsync(() async {
          uploadedCount = ctrl.syncModifiedRemoteEdits();
        });
        await tester.pumpAndSettle();
        expect(uploadedCount, 1);

        // Re-open in F3 Lister from remote server to prove remote bytes updated!
        await tester.runAsync(() async {
          ctrl.openLister(
            explicitPath: 'webdav://loopback-dav/server_readme.md',
          );
        });
        await tester.pumpAndSettle();
        expect(
          ctrl.listerSlice?.content,
          'Edited Remote Markdown v2 — Saved via F4 Auto-Upload!',
        );
        ctrl.closeDialog();
        await tester.pumpAndSettle();

        // 7. Directory Hotlist Upgrade: Pin Dual-Pane L+R Pair (Local ⇄ Remote), Edit Alias & Group, Restore Pair
        ctrl.openFavoritesHotlist();
        await tester.pumpAndSettle();
        expect(
          find.text('Directory Hotlist & Workspace Pairs'),
          findsOneWidget,
        );

        await tester.tap(find.text('+ Pin L+R Pair [W]'));
        await tester.pumpAndSettle();
        expect(ctrl.hotlistBookmarks.length, 1);
        expect(ctrl.hotlistBookmarks.first.isWorkspacePair, isTrue);

        // Customize Alias & Submenu Group
        final pairId = ctrl.hotlistBookmarks.first.id;
        ctrl.updateHotlistBookmark(
          pairId,
          label: 'Local Staging ⇄ WebDAV Prod',
          group: 'Deployments',
        );
        await tester.pumpAndSettle();
        expect(find.text('PINNED ▸ DEPLOYMENTS'), findsOneWidget);
        expect(find.text('Local Staging ⇄ WebDAV Prod'), findsOneWidget);
        ctrl.closeDialog();
        await tester.pumpAndSettle();

        // Disconnect Right Remote Pane back to local folder & navigate Left Pane into alpha_dir
        await tester.tap(find.text('⏏ Disconnect'));
        await tester.pumpAndSettle();
        expect(ctrl.rightTab.isRemoteVfs, isFalse);
        ctrl.navigateToPath('${tempLeft.path}/alpha_dir', side: PaneSide.left);
        await tester.pumpAndSettle();

        // Launch Dual-Pane L+R Workspace Pair from Hotlist -> restores BOTH Left & Right (Remote VFS)!
        ctrl.openFavoritesHotlist();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Local Staging ⇄ WebDAV Prod'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 140)),
        );
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pumpAndSettle();

        expect(
          Directory(ctrl.leftTab.summary.currentPath).resolveSymbolicLinksSync(),
          Directory(tempLeft.path).resolveSymbolicLinksSync(),
        );
        expect(ctrl.rightTab.summary.currentPath, 'webdav://loopback-dav/');

        // 8. Verify Material 3 UI renders Remote VFS breadcrumbs & modal cleanly
        ctrl.setUiFramework(UiFrameworkMode.material3);
        await tester.pumpAndSettle();
        expect(find.text('⏏ Disconnect'), findsOneWidget);
      } finally {
        stopPort.send(true);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        serverIsolate.kill(priority: Isolate.immediate);
      }
    },
  );

  testWidgets(
    'Tests Native macOS Menu Bar (PlatformMenuBar), Option 1 Grouped Clusters + Split Menus, and User-Customizable Quick Toolbar Section',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 920));

      Map<dynamic, dynamic>? latestNativeMenuPayload;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.menu, (call) async {
            if (call.method == 'Menu.setMenus') {
              latestNativeMenuPayload = call.arguments as Map<dynamic, dynamic>?;
            }
            return null;
          });

      try {
        await tester.pumpWidget(
          TcRootBootstrapper(
            initialSession: SessionData(
              uiFramework: UiFrameworkMode.macos,
              leftTabs: [tempLeft.path],
              activeLeftTab: 0,
              rightTabs: [tempRight.path],
              activeRightTab: 0,
              showHidden: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ctrl = tester
            .widget<FileRowContextMenuOverlay>(
              find.byType(FileRowContextMenuOverlay),
            )
            .controller;

        // 1. Verify Native macOS Menu Bar (PlatformMenuBar -> SystemChannels.menu)
        final platformMenuBar = tester.widget<PlatformMenuBar>(
          find.byType(PlatformMenuBar),
        );
        final topMenuLabels = platformMenuBar.menus
            .whereType<PlatformMenu>()
            .map((m) => m.label)
            .toList();
        expect(
          topMenuLabels,
          equals(['FerroPane', 'File', 'Select', 'Commands', 'Remote', 'View']),
        );
        expect(latestNativeMenuPayload, isNotNull);

        // 2. Verify Option 1 Split-Dropdown Menus (`Tools ▾` & `Select ▾`)
        await tester.ensureVisible(find.text('Tools'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tools'));
        await tester.pumpAndSettle();
        expect(
          find.text('Permissions, chmod & Quarantine…'),
          findsOneWidget,
        );
        expect(
          find.text('Checksums (CRC32 / MD5 / SHA-256)…'),
          findsOneWidget,
        );
        // Switch dropdown by scrolling back & tapping Select menu directly
        await tester.ensureVisible(find.text('Select'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Select'));
        await tester.pumpAndSettle();
        expect(find.text('Select by Wildcard Pattern…'), findsOneWidget);
        await tester.tap(find.text('Select by Wildcard Pattern…'));
        await tester.pumpAndSettle();
        expect(ctrl.activeDialog, ActiveDialog.selectPattern);
        ctrl.closeDialog();
        await tester.pumpAndSettle();

        // 3. Open Quick Toolbar Customizer (`Pins` button) & customize quick buttons
        await tester.ensureVisible(find.text('Pins'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pins'));
        await tester.pumpAndSettle();
        expect(
          find.text('Customize Quick Toolbar Section'),
          findsOneWidget,
        );

        // Pin 'Checksums' & 'New File' into the Quick Section and remove 'Home'
        expect(ctrl.isQuickToolbarItemEnabled('checksums'), isFalse);
        ctrl.toggleQuickToolbarItem('checksums');
        ctrl.toggleQuickToolbarItem('new_file');
        ctrl.toggleQuickToolbarItem('home');
        await tester.pumpAndSettle();

        expect(ctrl.isQuickToolbarItemEnabled('checksums'), isTrue);
        expect(ctrl.isQuickToolbarItemEnabled('new_file'), isTrue);
        expect(ctrl.isQuickToolbarItemEnabled('home'), isFalse);

        // Reorder 'checksums' upward & close modal
        final beforeIdx = ctrl.quickToolbarIds.indexOf('checksums');
        ctrl.moveQuickToolbarItem('checksums', -1);
        expect(ctrl.quickToolbarIds.indexOf('checksums'), beforeIdx - 1);

        ctrl.closeDialog();
        await tester.pumpAndSettle();

        // Newly pinned 'Checksums' and 'New File' buttons now appear directly on the Quick Bar!
        expect(find.text('Checksums'), findsOneWidget);
        expect(find.text('New File'), findsOneWidget);
        expect(find.text('Home'), findsNothing);

        // Verify Compact Preset and SessionData JSON round-trip persistence
        ctrl.applyQuickToolbarPreset(kCompactQuickToolbarIds);
        await tester.pumpAndSettle();
        expect(ctrl.quickToolbarIds, equals(kCompactQuickToolbarIds));

        final roundTrip = SessionData.fromJson(
          SessionData(
            uiFramework: UiFrameworkMode.macos,
            leftTabs: [tempLeft.path],
            activeLeftTab: 0,
            rightTabs: [tempRight.path],
            activeRightTab: 0,
            showHidden: false,
            quickToolbarItems: ['remote', 'checksums', 'terminal'],
          ).toJson(),
        );
        expect(
          roundTrip.quickToolbarItems,
          equals(['remote', 'checksums', 'terminal']),
        );
      } finally {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.menu, null);
      }
    },
  );
}

Future<void> _loopbackWebDavIsolateMain(SendPort readySendPort) async {
  final store = <String, (bool, List<int>)>{
    '/remote_docs': (true, const <int>[]),
    '/server_readme.md': (false, utf8.encode('Initial Remote Markdown v1')),
  };

  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final stopPort = ReceivePort();
  stopPort.listen((_) async {
    await server.close(force: true);
    stopPort.close();
  });

  readySendPort.send([server.port, stopPort.sendPort]);

  String normPath(String raw) {
    final decoded = Uri.decodeFull(raw);
    final parts = decoded
        .split('/')
        .where((s) => s.isNotEmpty && s != '.')
        .toList();
    return parts.isEmpty ? '/' : '/${parts.join('/')}';
  }

  await for (final req in server) {
    final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (!auth.startsWith('Basic ')) {
      req.response.statusCode = HttpStatus.unauthorized;
      await req.response.close();
      continue;
    }

    final path = normPath(req.uri.path);
    switch (req.method) {
      case 'PROPFIND':
        await req.drain<void>();
        final sb = StringBuffer(
          '<?xml version="1.0" encoding="utf-8"?><D:multistatus xmlns:D="DAV:">',
        );
        sb.write(
          '<D:response><D:href>$path/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat></D:response>',
        );
        store.forEach((k, v) {
          final lastSlash = k.lastIndexOf('/');
          final parent = lastSlash <= 0 ? '/' : k.substring(0, lastSlash);
          if (parent == path) {
            final isDir = v.$1;
            final bytes = v.$2;
            if (isDir) {
              sb.write(
                '<D:response><D:href>$k/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype><D:getlastmodified>Sun, 10 May 2026 14:22:33 GMT</D:getlastmodified></D:prop></D:propstat></D:response>',
              );
            } else {
              sb.write(
                '<D:response><D:href>$k</D:href><D:propstat><D:prop><D:resourcetype/><D:getcontentlength>${bytes.length}</D:getcontentlength><D:getlastmodified>Sun, 10 May 2026 14:22:33 GMT</D:getlastmodified></D:prop></D:propstat></D:response>',
              );
            }
          }
        });
        sb.write('</D:multistatus>');
        req.response.statusCode = 207;
        req.response.headers.contentType = ContentType('application', 'xml');
        req.response.write(sb.toString());
        await req.response.close();
        break;

      case 'GET':
        final entry = store[path];
        if (entry != null && !entry.$1) {
          req.response.statusCode = HttpStatus.ok;
          req.response.add(entry.$2);
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        await req.response.close();
        break;

      case 'PUT':
        final builder = BytesBuilder();
        await for (final chunk in req) {
          builder.add(chunk);
        }
        store[path] = (false, builder.takeBytes());
        req.response.statusCode = HttpStatus.created;
        await req.response.close();
        break;

      case 'MKCOL':
        await req.drain<void>();
        store[path] = (true, const <int>[]);
        req.response.statusCode = HttpStatus.created;
        await req.response.close();
        break;

      case 'DELETE':
        await req.drain<void>();
        store.remove(path);
        req.response.statusCode = HttpStatus.noContent;
        await req.response.close();
        break;

      default:
        await req.drain<void>();
        req.response.statusCode = HttpStatus.methodNotAllowed;
        await req.response.close();
    }
  }
}
