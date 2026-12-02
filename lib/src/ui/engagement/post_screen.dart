import 'dart:async';

import '../../content/doc.dart';
import '../../content/doc_view.dart';
import '../../models/engagement.dart';
import '../common.dart';
import 'changelog_screen.dart';
import '../help/article_screen.dart';
import '../material.dart';
import '../messenger/messenger_style.dart';
import '../scope.dart';

/// A news post from the messenger's home.
class PostScreen extends StatelessWidget {
  const PostScreen({super.key, required this.postId, this.title});

  final String postId;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final scope = Agent44Scope.of(context);
    return BrandBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: BrandBackdrop.appBar(context, title: Text(scope.strings.latestNews)),
        body: AsyncView<(Post, MediaResolver)>(
          load: () async {
            final result = await scope.client.engagement.post(postId);
            unawaited(scope.client.engagement.trackPost(postId, InAppMessageEvent.shown));
            unawaited(scope.client.engagement.trackPost(postId, InAppMessageEvent.clicked));
            return result;
          },
          builder: (context, value, _) {
            final (post, media) = value;
            return ListView(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
              children: [
                if (post.image != null) MainImage(src: post.image!, media: media),
                Text(shortTime(post.publishedAt, scope.strings), style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 6),
                Text(post.title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                if (post.doc != null)
                  DocView(
                    doc: post.doc!,
                    media: media,
                    onOpenArticle: (id) => scope.push(context, ArticleScreen(articleId: id)),
                  )
                else if (post.excerpt != null)
                  Text(post.excerpt!),
              ],
            );
          },
        ),
      ),
    );
  }
}
