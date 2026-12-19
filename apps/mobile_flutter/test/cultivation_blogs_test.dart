import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/widgets/page_navigation.dart';
import 'package:aqualedger_mobile/features/blogs/cultivation_blog.dart';
import 'package:aqualedger_mobile/features/blogs/cultivation_blogs_screen.dart';
import 'package:aqualedger_mobile/features/farmer/compact_farmer_home.dart';
import 'package:aqualedger_mobile/features/farmer/moon_phase_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<void> _noop() async {}

Future<(GoRouter, GlobalKey)> _mount(
  WidgetTester tester, {
  String location = '/farmer/blogs',
  Size size = const Size(390, 844),
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final font = FontLoader('Manrope')
    ..addFont(rootBundle.load('assets/fonts/Manrope-Variable.ttf'));
  final telugu = FontLoader('Noto Sans Telugu')
    ..addFont(rootBundle.load('assets/fonts/NotoSansTelugu-Bold.ttf'));
  await tester.runAsync(() async {
    await Future.wait([font.load(), telugu.load()]);
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
        path: '/farmer/home',
        builder: (_, _) => CompactFarmerHome(
          identity: null,
          totals: null,
          loading: false,
          failed: false,
          onRefresh: _noop,
          onRetry: () {},
        ),
      ),
      GoRoute(
        path: '/farmer/blogs',
        builder: (_, state) => PageNavigation(
          path: state.uri.path,
          child: CultivationBlogsScreen(
            initialCategory: BlogCategory.fromSlug(
              state.uri.queryParameters['category'],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/farmer/blogs/:id',
        builder: (_, state) => PageNavigation(
          path: state.uri.path,
          child: CultivationBlogArticleScreen(id: state.pathParameters['id']!),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: AquaTheme.light,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final context = key.currentContext!;
    for (final image in cultivationBlogs.map((blog) => blog.image).toSet()) {
      await precacheImage(ResizeImage(AssetImage(image), width: 480), context);
      await precacheImage(ResizeImage(AssetImage(image), width: 1200), context);
    }
  });
  await tester.pumpAndSettle();
  return (router, key);
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  if (Platform.environment['BLUETRACE_CAPTURE_BLOGS'] != '1') return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final output = Directory(
      '../../preview/cultivation-blogs-implemented-20261214',
    );
    output.createSync(recursive: true);
    File(
      '${output.path}/$name.png',
    ).writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  test('all starter articles have valid assets, sources and distinct IDs', () {
    expect(
      cultivationBlogs.map((blog) => blog.id).toSet().length,
      cultivationBlogs.length,
    );
    for (final blog in cultivationBlogs) {
      expect(File(blog.image).existsSync(), isTrue, reason: blog.image);
      expect(blog.sections.length, greaterThanOrEqualTo(3));
      expect(
        blog.sections.map((section) => section.heading).toSet().length,
        blog.sections.length,
      );
      expect(blog.sources, isNotEmpty);
      expect(blogById(blog.id), same(blog));
      expect(blog.shareText, contains(blog.title));
      expect(blog.shareText, isNot(contains('Author name')));
      for (final source in blog.sources) {
        expect(Uri.parse(source.url).scheme, 'https');
        expect(blog.shareText, contains(source.url));
      }
      expect(relatedBlogs(blog).any((other) => other.id == blog.id), isFalse);
    }
    expect(blogById('missing'), isNull);
    expect(BlogCategory.fromSlug('invalid'), isNull);
    expect(parentDestination('/farmer/blogs/ehp'), '/farmer/blogs');
    expect(parentDestination('/farmer/blogs'), '/farmer/home');
    expect(blogsInCategory(BlogCategory.diseases).length, 3);
  });

  testWidgets(
    'home section is directly above Moon Phase and cards open blogs',
    (tester) async {
      final (router, boundary) = await _mount(tester, location: '/farmer/home');
      await tester.scrollUntilVisible(
        find.byType(MoonPhaseSection),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('compact-home-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        tester.getTopLeft(find.byType(CultivationBlogsSection)).dy,
        lessThan(tester.getTopLeft(find.byType(MoonPhaseSection)).dy),
      );
      expect(find.text('Read article'), findsNothing);
      await _capture(tester, boundary, 'home');
      final card = find.byKey(const ValueKey('home-blog-white-spot-disease'));
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/farmer/blogs/white-spot-disease');
      expect(
        find.text('White Spot Disease: Signs & Prevention'),
        findsOneWidget,
      );
    },
  );

  testWidgets('View All opens the library and returning restores Home', (
    tester,
  ) async {
    final (router, _) = await _mount(tester, location: '/farmer/home');
    final all = find.byKey(const ValueKey('blogs-view-all'));
    await tester.ensureVisible(all);
    await tester.pumpAndSettle();
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/blogs');
    expect(find.byType(BlogListCard), findsNWidgets(5));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/home');
    expect(all.hitTestable(), findsOneWidget);
  });

  for (final category in BlogCategory.values) {
    testWidgets('${category.label} filters only matching blogs', (
      tester,
    ) async {
      final (_, boundary) = await _mount(tester);
      final chip = find.byKey(ValueKey('blog-category-${category.slug}'));
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
      final cards = tester
          .widgetList<BlogListCard>(find.byType(BlogListCard))
          .toList();
      expect(cards.every((card) => card.blog.category == category), isTrue);
      expect(cards.length, blogsInCategory(category).length);
      if (cards.isEmpty) {
        expect(find.text('No blogs in ${category.label} yet.'), findsOneWidget);
        await _capture(tester, boundary, 'empty-${category.slug}');
        await tester.tap(find.text('Browse all blogs'));
        await tester.pumpAndSettle();
        expect(find.byType(BlogListCard), findsNWidgets(5));
      }
    });
  }

  testWidgets(
    'empty categories remain usable in short windows with large text',
    (tester) async {
      await _mount(tester, size: const Size(640, 320), scale: 2);
      for (final category in [
        BlogCategory.communityNews,
        BlogCategory.farmersStories,
      ]) {
        final chip = find.byKey(ValueKey('blog-category-${category.slug}'));
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final browse = find.text('Browse all blogs');
        await tester.ensureVisible(browse);
        await tester.pumpAndSettle();
        await tester.tap(browse);
        await tester.pumpAndSettle();
        expect(find.byType(BlogListCard), findsWidgets);
      }
    },
  );

  testWidgets('article Back preserves selected library category', (
    tester,
  ) async {
    await _mount(tester);
    final chip = find.byKey(const ValueKey('blog-category-diseases'));
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('blog-card-ehp')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
    expect(find.byType(BlogListCard), findsNWidgets(3));
  });

  testWidgets(
    'unknown article is recoverable and direct article Back opens library',
    (tester) async {
      final (router, _) = await _mount(
        tester,
        location: '/farmer/blogs/unknown',
      );
      expect(find.text('This blog is unavailable.'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/farmer/blogs');
    },
  );

  testWidgets('contents links scroll to sections and related blogs open', (
    tester,
  ) async {
    final (router, boundary) = await _mount(
      tester,
      location: '/farmer/blogs/white-spot-disease',
    );
    await _capture(tester, boundary, 'article-top');
    final toc = find.byKey(const ValueKey('blog-toc-Prevention'));
    await tester.ensureVisible(toc);
    await tester.pumpAndSettle();
    await tester.tap(toc);
    await tester.pumpAndSettle();
    final heading = find.byKey(const ValueKey('blog-heading-Prevention'));
    expect(heading.hitTestable(), findsOneWidget);
    await _capture(tester, boundary, 'article-body');
    final related = find.byKey(const ValueKey('blog-card-vibrio-infection'));
    await tester.ensureVisible(related);
    await tester.pumpAndSettle();
    await tester.tap(related);
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/blogs/vibrio-infection');
    expect(
      find.text(blogById('vibrio-infection')!.title).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets(
    'native sharing receives full article and clipboard copies the same content',
    (tester) async {
      MethodCall? share;
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(blogShareChannel, (call) async {
        share = call;
        return null;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(blogShareChannel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      await _mount(tester, location: '/farmer/blogs/ehp');
      await tester.tap(find.byKey(const ValueKey('blog-share')));
      await tester.pumpAndSettle();
      final article = blogById('ehp')!;
      expect(share!.method, 'shareArticle');
      expect((share!.arguments as Map)['text'], article.shareText);
      await tester.tap(find.byKey(const ValueKey('blog-copy')));
      await tester.pumpAndSettle();
      expect(copied, article.shareText);
      expect(find.text('Article copied'), findsOneWidget);
    },
  );

  testWidgets('share failure keeps article usable and copy available', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(blogShareChannel, (_) async {
      throw PlatformException(code: 'sharing_unavailable');
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(blogShareChannel, null),
    );
    await _mount(tester, location: '/farmer/blogs/ehp');
    await tester.tap(find.byKey(const ValueKey('blog-share')));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not open sharing. You can copy the article instead.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('blog-copy')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('platforms without native sharing copy full article instead', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(blogShareChannel, (_) async => null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(blogShareChannel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    await _mount(tester, location: '/farmer/blogs/ehp');
    messenger.setMockMethodCallHandler(blogShareChannel, (_) async {
      throw MissingPluginException();
    });
    await tester.tap(find.byKey(const ValueKey('blog-share')));
    await tester.pumpAndSettle();
    expect(copied, blogById('ehp')!.shareText);
    expect(find.text('Article copied'), findsOneWidget);
  });

  testWidgets('system Back returns to the filtered blog library', (
    tester,
  ) async {
    final (router, _) = await _mount(
      tester,
      location: '/farmer/blogs?category=diseases',
    );
    await tester.tap(find.byKey(const ValueKey('blog-card-ehp')));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/farmer/blogs');
    expect(
      tester
          .widget<ChoiceChip>(
            find.byKey(const ValueKey('blog-category-diseases')),
          )
          .selected,
      isTrue,
    );
  });

  for (final (size, scale) in [
    (const Size(390, 844), 1.0),
    (const Size(320, 740), 2.0),
    (const Size(844, 390), 1.0),
    (const Size(768, 1024), 1.0),
  ]) {
    testWidgets('library and article fit $size with text scale $scale', (
      tester,
    ) async {
      final (router, boundary) = await _mount(tester, size: size, scale: scale);
      expect(tester.takeException(), isNull);
      await _capture(tester, boundary, 'library-${size.width.toInt()}-$scale');
      await tester.tap(
        find.byKey(const ValueKey('blog-card-white-spot-disease')),
      );
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/farmer/blogs/white-spot-disease');
      expect(tester.takeException(), isNull);
      await _capture(tester, boundary, 'article-${size.width.toInt()}-$scale');
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -1800),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
