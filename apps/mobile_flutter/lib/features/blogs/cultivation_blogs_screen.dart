import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../core/widgets/page_navigation.dart';
import 'cultivation_blog.dart';

const _text = TextStyle(fontFamily: 'Manrope', color: AquaColors.ink);
const blogShareChannel = MethodChannel('bluetrace/cultivation_blogs');

class CultivationBlogsSection extends StatelessWidget {
  const CultivationBlogsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
    return Column(
      key: const ValueKey('home-cultivation-blogs'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Cultivation Blogs',
                style: _text.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton(
              key: const ValueKey('blogs-view-all'),
              onPressed: () => context.push('/farmer/blogs'),
              child: Text(
                'View All',
                style: _text.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AquaColors.brand,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, box) {
            final width = ((box.maxWidth - 10) / 2.25).clamp(124.0, 220.0);
            return SizedBox(
              height: 94 + 13 * scale * 2 * 1.35 + 20,
              child: ListView.separated(
                key: const ValueKey('home-blog-cards'),
                scrollDirection: Axis.horizontal,
                itemCount: cultivationBlogs.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final blog = cultivationBlogs[index];
                  return SizedBox(
                    width: width,
                    child: Material(
                      color: Colors.white,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: AquaColors.line),
                      ),
                      child: InkWell(
                        key: ValueKey('home-blog-${blog.id}'),
                        onTap: () => context.push('/farmer/blogs/${blog.id}'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            BlogImage(blog: blog, height: 94),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                              child: Text(
                                blog.cardTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: _text.copyWith(
                                  fontSize: 13,
                                  height: 1.35,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ],
    );
  }
}

class CultivationBlogsScreen extends StatefulWidget {
  const CultivationBlogsScreen({super.key, this.initialCategory});
  final BlogCategory? initialCategory;

  @override
  State<CultivationBlogsScreen> createState() => _CultivationBlogsScreenState();
}

class _CultivationBlogsScreenState extends State<CultivationBlogsScreen> {
  late BlogCategory? _category = widget.initialCategory;

  @override
  Widget build(BuildContext context) {
    final blogs = blogsInCategory(_category);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: _blogAppBar(context, '/farmer/home'),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(
                    'Categories',
                    style: _text.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                SingleChildScrollView(
                  key: const ValueKey('blog-category-filters'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Row(
                    children: [
                      _categoryChip(null),
                      for (final category in BlogCategory.values) ...[
                        const SizedBox(width: 8),
                        _categoryChip(category),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: blogs.isEmpty
                      ? Center(
                          child: SingleChildScrollView(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.menu_book_outlined,
                                    color: AquaColors.muted,
                                    size: 36,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'No blogs in ${_category!.label} yet.',
                                    textAlign: TextAlign.center,
                                    style: _text.copyWith(fontSize: 16),
                                  ),
                                  const SizedBox(height: 8),
                                  TextButton(
                                    onPressed: () =>
                                        setState(() => _category = null),
                                    child: const Text('Browse all blogs'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          key: PageStorageKey(
                            'blog-list-${_category?.slug ?? 'all'}',
                          ),
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          itemCount: blogs.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) =>
                              BlogListCard(blog: blogs[index]),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _categoryChip(BlogCategory? category) => ChoiceChip(
    key: ValueKey('blog-category-${category?.slug ?? 'all'}'),
    label: Text(category?.label ?? 'All'),
    selected: _category == category,
    showCheckmark: false,
    selectedColor: AquaColors.brand,
    backgroundColor: Colors.white,
    side: BorderSide(
      color: _category == category ? AquaColors.brand : AquaColors.line,
    ),
    shape: const StadiumBorder(),
    labelStyle: _text.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: _category == category ? Colors.white : AquaColors.ink,
    ),
    onSelected: (_) => setState(() => _category = category),
  );
}

class BlogListCard extends StatelessWidget {
  const BlogListCard({super.key, required this.blog});
  final CultivationBlog blog;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: AquaColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      key: ValueKey('blog-card-${blog.id}'),
      onTap: () => context.push('/farmer/blogs/${blog.id}'),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: BlogImage(blog: blog, width: 64, height: 64),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      blog.cardTitle,
                      style: _text.copyWith(
                        fontSize: 15,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      blog.category.label,
                      style: _text.copyWith(
                        fontSize: 12,
                        color: AquaColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class BlogImage extends StatelessWidget {
  const BlogImage({
    super.key,
    required this.blog,
    this.width,
    required this.height,
  });
  final CultivationBlog blog;
  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) => Image.asset(
    blog.image,
    width: width ?? double.infinity,
    height: height,
    fit: BoxFit.cover,
    cacheWidth: height < 120 ? 480 : 1200,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) => Container(
      width: width ?? double.infinity,
      height: height,
      color: AquaColors.surfaceLow,
      alignment: Alignment.center,
      child: const Icon(Icons.menu_book_outlined, color: AquaColors.brand),
    ),
  );
}

class CultivationBlogArticleScreen extends StatefulWidget {
  const CultivationBlogArticleScreen({super.key, required this.id});
  final String id;

  @override
  State<CultivationBlogArticleScreen> createState() =>
      _CultivationBlogArticleScreenState();
}

class _CultivationBlogArticleScreenState
    extends State<CultivationBlogArticleScreen> {
  final _scroll = ScrollController();
  final _anchors = <String, GlobalKey>{};

  @override
  void didUpdateWidget(CultivationBlogArticleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      _anchors.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  GlobalKey _anchor(String name) => _anchors.putIfAbsent(name, GlobalKey.new);

  Future<void> _jump(String heading) async {
    final target = _anchor(heading).currentContext;
    if (target != null) {
      await Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copy(CultivationBlog blog) async {
    try {
      await Clipboard.setData(ClipboardData(text: blog.shareText));
      _message('Article copied');
    } on PlatformException {
      _message('Could not copy the article. Please try again.');
    }
  }

  Future<void> _share(CultivationBlog blog) async {
    try {
      await blogShareChannel.invokeMethod<void>('shareArticle', {
        'title': blog.title,
        'text': blog.shareText,
      });
    } on MissingPluginException {
      await _copy(blog);
    } on PlatformException {
      _message('Could not open sharing. You can copy the article instead.');
    }
  }

  Future<void> _openSource(BlogSource source) async {
    try {
      final opened = await launchUrl(
        Uri.parse(source.url),
        mode: LaunchMode.externalApplication,
      );
      if (!opened) _message('Could not open the source. Please try again.');
    } on Exception {
      _message('Could not open the source. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final article = blogById(widget.id);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: _blogAppBar(context, '/farmer/blogs'),
      body: SafeArea(
        top: false,
        child: article == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'This blog is unavailable.',
                        style: _text.copyWith(fontSize: 16),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => context.go('/farmer/blogs'),
                        child: const Text('Browse blogs'),
                      ),
                    ],
                  ),
                ),
              )
            : Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: SingleChildScrollView(
                    key: ValueKey('blog-article-${article.id}'),
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: AquaColors.brandSoft,
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              child: Text(
                                article.category.label,
                                style: _text.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AquaColors.brand,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Center(
                          child: Text(
                            article.title,
                            key: const ValueKey('blog-article-title'),
                            textAlign: TextAlign.center,
                            style: _text.copyWith(
                              fontSize: 24,
                              height: 1.35,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Center(
                          child: Text(
                            '${article.author} · ${article.publishedDate}',
                            textAlign: TextAlign.center,
                            style: _text.copyWith(
                              fontSize: 12,
                              height: 1.6,
                              color: AquaColors.muted,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Center(
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 10,
                            children: [
                              Text(
                                'Share article',
                                style: _text.copyWith(
                                  fontSize: 13,
                                  color: AquaColors.muted,
                                ),
                              ),
                              _ShareButton(
                                key: const ValueKey('blog-share'),
                                label: 'Share article',
                                icon: Icons.share_outlined,
                                onPressed: () => _share(article),
                              ),
                              _ShareButton(
                                key: const ValueKey('blog-copy'),
                                label: 'Copy article',
                                icon: Icons.copy_outlined,
                                onPressed: () => _copy(article),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                        LayoutBuilder(
                          builder: (context, box) => Semantics(
                            image: true,
                            label: article.imageDescription,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: BlogImage(
                                blog: article,
                                height: box.maxWidth * 9 / 16,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Illustrative image',
                          style: _text.copyWith(
                            fontSize: 11,
                            color: AquaColors.muted,
                          ),
                        ),
                        const SizedBox(height: 22),
                        _body(article.introduction),
                        const SizedBox(height: 24),
                        Container(
                          key: const ValueKey('blog-contents'),
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AquaColors.surfaceLow,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Contents',
                                style: _text.copyWith(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 6),
                              for (final heading in [
                                ...article.sections.map(
                                  (section) => section.heading,
                                ),
                                'Sources',
                                'Related blogs',
                              ])
                                TextButton(
                                  key: ValueKey('blog-toc-$heading'),
                                  style: TextButton.styleFrom(
                                    alignment: Alignment.centerLeft,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                      horizontal: 0,
                                    ),
                                    minimumSize: const Size(48, 44),
                                  ),
                                  onPressed: () => _jump(heading),
                                  child: Text(
                                    heading,
                                    style: _text.copyWith(
                                      fontSize: 15,
                                      color: AquaColors.brand,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        for (final section in article.sections) ...[
                          const SizedBox(height: 30),
                          _heading(section.heading),
                          const SizedBox(height: 12),
                          _body(section.body),
                        ],
                        const SizedBox(height: 30),
                        _heading('Sources'),
                        const SizedBox(height: 8),
                        for (final source in article.sources)
                          TextButton(
                            style: TextButton.styleFrom(
                              alignment: Alignment.centerLeft,
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: () => _openSource(source),
                            child: Text(
                              source.label,
                              style: _text.copyWith(
                                fontSize: 14,
                                height: 1.5,
                                color: AquaColors.brand,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        const SizedBox(height: 30),
                        _heading('Related blogs'),
                        const SizedBox(height: 14),
                        for (final related in relatedBlogs(article)) ...[
                          BlogListCard(blog: related),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _heading(String heading) => Semantics(
    key: ValueKey('blog-heading-$heading'),
    header: true,
    child: Text(
      heading,
      key: _anchor(heading),
      style: _text.copyWith(
        fontSize: 21,
        height: 1.4,
        fontWeight: FontWeight.w800,
        color: AquaColors.brand,
      ),
    ),
  );

  Widget _body(String body) =>
      SelectableText(body, style: _text.copyWith(fontSize: 16, height: 1.7));
}

class _ShareButton extends StatelessWidget {
  const _ShareButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
    tooltip: label,
    style: IconButton.styleFrom(
      backgroundColor: AquaColors.brandSoft,
      foregroundColor: AquaColors.brand,
      minimumSize: const Size(48, 48),
    ),
    onPressed: onPressed,
    icon: Icon(icon, size: 22),
  );
}

AppBar _blogAppBar(BuildContext context, String fallback) => AppBar(
  backgroundColor: AquaColors.brand,
  foregroundColor: Colors.white,
  surfaceTintColor: Colors.transparent,
  systemOverlayStyle: SystemUiOverlayStyle.light,
  title: const Text(
    'Cultivation Blogs',
    style: TextStyle(
      fontFamily: 'Manrope',
      fontSize: 18,
      fontWeight: FontWeight.w700,
    ),
  ),
  leading:
      pageBackButton(context) ??
      BackButton(
        onPressed: () {
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          } else {
            context.go(fallback);
          }
        },
      ),
);
