/// Every piece of text the SDK's screens show. Pass your own to
/// [Agent44.configure] to translate or reword them.
class Agent44Strings {
  const Agent44Strings({
    this.messengerTitle = 'Messages',
    this.newConversation = 'Send us a message',
    this.recentConversations = 'Your conversations',
    this.seeAllConversations = 'See all',
    this.noConversations = 'No conversations yet',
    this.composerHint = 'Compose your message…',
    this.send = 'Send',
    this.attach = 'Attach',
    this.attachPhoto = 'Photo',
    this.attachFile = 'File',
    this.attachPhotoTooltip = 'Attach a photo',
    this.you = 'You',
    this.support = 'Support',
    this.closedConversation = 'This conversation is closed. Write to reopen it.',
    this.rateTitle = 'How did we do?',
    this.rateCommentHint = 'Anything to add? (optional)',
    this.rateSubmit = 'Send rating',
    this.rateThanks = 'Thanks for your rating',
    this.emailCaptureTitle = 'Get the reply by email',
    this.emailCaptureBody = 'We\'ll answer here, and email you too in case you\'ve left.',
    this.emailCaptureLabel = 'Your email',
    this.emailCaptureHint = 'you@example.com',
    this.emailCaptureSave = 'Save',
    this.emailCaptureDismiss = 'No thanks',
    this.emailCaptureInvalid = 'That doesn\'t look like an email address.',
    this.emailCaptureSaved = 'We\'ll email replies to {email}. Check your inbox to confirm it\'s yours.',
    this.emailCaptureSavedConfirmed = 'We\'ll email replies to {email} too.',
    this.sources = 'Sources',
    this.helpTitle = 'Help',
    this.searchHelp = 'Search for help',
    this.noResults = 'No articles match',
    this.searchTitle = 'Search',
    this.clearSearch = 'Clear',
    this.cantFindIt = 'Can\'t find it?',
    this.askAi = 'Ask AI',
    this.askAiHint = 'Ask a question…',
    this.askAiNoAnswer = 'We couldn\'t find an answer in our help articles.',
    this.askAiInterrupted = 'The answer was cut off. Try again.',
    this.contactTeam = 'Talk to the team',
    this.wasThisHelpful = 'Was this helpful?',
    this.yes = 'Yes',
    this.no = 'No',
    this.feedbackThanks = 'Thanks for the feedback',
    this.articles = 'Articles',
    this.collections = 'Collections',
    this.featured = 'Popular articles',
    this.latestNews = 'Latest news',
    this.whatsNew = 'What\'s new',
    this.changelogTitle = 'What\'s new',
    this.changelogEmpty = 'No updates yet',
    this.loadMore = 'Load more',
    this.labelNew = 'New',
    this.labelImproved = 'Improved',
    this.labelFixed = 'Fixed',
    this.retry = 'Try again',
    this.somethingWentWrong = 'Something went wrong',
    this.offline = 'You\'re offline. Check your connection and try again.',
    this.close = 'Close',
    this.reply = 'Reply',
    this.replyHint = 'Reply…',
    this.updateNow = 'Update now',
    this.contactSupport = 'Contact support',
    this.version = 'Version {version}',
    this.fromWorkspace = 'from {name}',
    this.chatTitle = 'Chat',
    this.online = 'Online',
    this.aiAnswersRightAway = '{name} answers right away',
    this.today = 'Today',
    this.yesterday = 'Yesterday',
    this.sent = 'Sent',
    this.sending = 'Sending…',
    this.notSent = 'Not sent. Check your connection.',
    this.deleteUnsent = 'Delete',
    this.typing = '{name} is typing…',
    this.history = 'Previous conversations',
    this.searchHelpTooltip = 'Search help',
    this.submit = 'Send',
    this.firstReplyNote = 'We\'ll get back to you here as soon as we can.',
    this.aiLabel = 'AI',
    this.chatWithUs = 'Chat with us',
    this.newConversationShort = 'New conversation',
    this.startCardTitle = 'How can we help?',
    this.homeGreeting = 'Hi there!',
    this.homeTab = 'Home',
    this.updatesTab = 'Updates',
    this.unreadConversations = '{n} unread',
    this.unreadReply = 'Unread reply',
    this.incomingMessage = '{name}: {message}',
    this.sentAFile = 'Sent a file',
    this.recentMessage = 'Recent message',
    this.latestUpdates = 'Latest updates',
    this.earlier = 'Earlier',
    this.askQuestion = 'Ask a question',
    this.conversationWith = '{name} support',
    this.articleCount = '{n} articles',
    this.articleCountOne = '1 article',
    this.poweredBy = 'Powered by',
    this.justNow = 'now',
    this.minutesAgo = '{n}m',
    this.hoursAgo = '{n}h',
    this.monthsShort = const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
    this.dayMonth = '{day} {month}',
    this.dayMonthYear = '{day} {month} {year}',
    this.ratingStar = '{n} of {total}',
    this.playVideo = 'Play {provider} video',
    this.gif = 'GIF',
    this.citation = 'source {n}',
    this.citationWithTitle = 'Source {n}: {title}',
    this.attachmentLimit = 'You can attach up to 10 files to a message',
    this.attachmentUnsupported = 'Attach an image, a PDF or a text file',
    this.attachmentTooLarge = 'Files can be up to 10 MB',
    this.attachmentPermissionDenied = 'Allow access to your photos in Settings to attach one',
    this.attachmentPickFailed = 'Couldn\'t open that file. Try again.',
    this.surveyCommentHint = 'Tell us more (optional)',
    this.surveyAnswerHint = 'Your answer',
    this.surveyNotLikely = 'Not likely',
    this.surveyVeryLikely = 'Very likely',
    this.surveyScore = '{n} out of {total}',
    this.surveyStoreTitle = 'Thanks! Would you rate us on the store too?',
    this.surveyStoreBody = 'It takes a moment and helps a lot.',
    this.surveyRateOnStore = 'Rate the app',
    this.notNow = 'Not now',
    this.confirmWorking = 'Confirmed. Working on it…',
    this.confirmDone = 'Done',
    this.confirmFailed = "That didn't work. The team will follow up.",
    this.confirmCancelled = 'Cancelled',
    this.confirmExpired = 'This request expired.',
    this.supportUnavailable = 'Support isn\'t available right now.',
    this.keySetupTitle = 'agent44 isn\'t set up',
    this.keySetupHowTo = 'To get a key',
    this.keySetupSteps = const [
      'In the agent44 dashboard, open Settings › Apps.',
      'Pick your app (or add it), then open SDK & keys.',
      'Create an SDK key and copy it: it starts with a44_pub_.',
      'Pass it to Agent44.configure (publicKey, or publicKeyIos / publicKeyAndroid) and restart the app.',
    ],
    this.keySetupDebugOnly = 'Only debug builds show these steps.',
  });

  final String messengerTitle;
  final String newConversation;
  final String recentConversations;
  final String seeAllConversations;
  final String noConversations;
  final String composerHint;
  final String send;

  /// The composer's paperclip, which attaches a file (a PDF, a text file or an image).
  final String attach;

  /// The label of a photo in the chat while it loads.
  final String attachPhoto;

  /// The name shown for an audio clip of unknown length.
  final String attachFile;

  /// The composer's photo button, for screen readers.
  final String attachPhotoTooltip;
  final String you;
  final String support;
  final String closedConversation;
  final String rateTitle;
  final String rateCommentHint;
  final String rateSubmit;
  final String rateThanks;

  /// The card asking an anonymous user for an email address, so the team's reply reaches
  /// them after they've left ([Conversation.askEmail]).
  final String emailCaptureTitle;
  final String emailCaptureBody;

  /// The email field's label, for screen readers.
  final String emailCaptureLabel;

  /// The email field's placeholder, here and on a workflow's Email question.
  final String emailCaptureHint;
  final String emailCaptureSave;

  /// The card's close button, for screen readers.
  final String emailCaptureDismiss;

  /// Shown under an email field when the address isn't one.
  final String emailCaptureInvalid;

  /// Shown once the address is saved; `{email}` is the address.
  final String emailCaptureSaved;

  /// Shown once saved when the address is already confirmed; `{email}` is the address.
  final String emailCaptureSavedConfirmed;
  final String sources;
  final String helpTitle;
  final String searchHelp;
  final String noResults;

  /// The help search's title.
  final String searchTitle;

  /// The button that empties the help search's field, for screen readers.
  final String clearSearch;

  /// Over the button that starts a conversation, under the help search's results.
  final String cantFindIt;
  final String askAi;
  final String askAiHint;
  final String askAiNoAnswer;

  /// Under an AI answer that stopped before it finished.
  final String askAiInterrupted;
  final String contactTeam;
  final String wasThisHelpful;
  final String yes;
  final String no;
  final String feedbackThanks;
  final String articles;
  final String collections;
  final String featured;
  final String latestNews;
  final String whatsNew;
  final String changelogTitle;

  /// The changelog when it has no updates.
  final String changelogEmpty;
  final String loadMore;
  final String labelNew;
  final String labelImproved;
  final String labelFixed;
  final String retry;
  final String somethingWentWrong;
  final String offline;
  final String close;
  final String reply;
  final String replyHint;
  final String updateNow;

  /// The quiet button under a force update's "Update now": opens the chat over it, for
  /// someone who can't update (an old phone, a managed device) to reach the team.
  final String contactSupport;

  /// The label over a recommended update: "Version 2.4".
  final String version;

  /// After the sender's name on a chat message: "Priya from Lingoroo".
  final String fromWorkspace;

  /// The chat's title when the workspace has no name.
  final String chatTitle;

  /// Next to the green dot when the team is around.
  final String online;

  /// The status line when the AI agent answers first; `{name}` is its name.
  final String aiAnswersRightAway;
  final String today;
  final String yesterday;

  /// Under the user's last message.
  final String sent;

  /// Under the user's last message while it's on its way.
  final String sending;

  /// Under a message that couldn't be sent because agent44 couldn't be reached, next to
  /// [retry] and [deleteUnsent]. A message agent44 refused shows its reason instead.
  final String notSent;

  /// The button that deletes a message that couldn't be sent.
  final String deleteUnsent;

  /// What a screen reader says for the typing indicator under the thread; `{name}` is who
  /// is writing (the AI agent's name with [aiLabel], or a teammate's).
  final String typing;

  /// The header button that lists every conversation.
  final String history;
  final String searchHelpTooltip;

  /// A field's button.
  final String submit;

  /// After the user's first message, when there's no expected reply time.
  final String firstReplyNote;

  /// The pill next to the AI agent's name.
  final String aiLabel;

  /// The launcher's tooltip.
  final String chatWithUs;
  final String newConversationShort;

  /// The second line of the messenger home's greeting, in grey.
  final String startCardTitle;

  /// The first line of the messenger home's greeting when the workspace has none.
  final String homeGreeting;

  /// The messenger's tabs. The other two are [messengerTitle] and [helpTitle].
  final String homeTab;
  final String updatesTab;

  /// The badge on the messages tab, for screen readers; `{n}` is how many conversations
  /// have replies the user hasn't read. See [unreadConversationsLabel].
  final String unreadConversations;

  /// For screen readers, on a conversation's unread dot.
  final String unreadReply;

  /// Read out by screen readers when a reply arrives while the chat is open; `{name}` is
  /// who wrote it and `{message}` its text (or [sentAFile]). See [incomingMessageLabel].
  final String incomingMessage;

  /// [incomingMessage]'s text for a reply with only files.
  final String sentAFile;

  /// Over the latest conversation on the messenger's home.
  final String recentMessage;

  /// The title of the changelog, and the home's section with the newest update.
  final String latestUpdates;

  /// Over older conversations and changelog updates.
  final String earlier;

  /// The button that starts a conversation from the messages tab.
  final String askQuestion;

  /// A conversation without a subject; `{name}` is the workspace's name.
  final String conversationWith;

  /// Under a help collection; `{n}` is how many articles it has. See [articleCountLabel].
  final String articleCount;

  /// [articleCount] for one article.
  final String articleCountOne;

  /// Before the agent44 mark at the bottom of the messenger home.
  final String poweredBy;

  /// A time less than a minute ago, in the conversation lists and on articles.
  final String justNow;

  /// A time less than an hour ago; `{n}` is the minutes. See [minutesAgoLabel].
  final String minutesAgo;

  /// A time earlier today; `{n}` is the hours. See [hoursAgoLabel].
  final String hoursAgo;

  /// The months' short names, January first (12 of them). See [shortDate].
  final List<String> monthsShort;

  /// A date this year; `{day}` is the day of the month and `{month}` its short name.
  final String dayMonth;

  /// A date in another year: [dayMonth] with `{year}`.
  final String dayMonthYear;

  /// The rating's star buttons, for screen readers; `{n}` is the star, `{total}` how many.
  final String ratingStar;

  /// The play button on an article's video, for screen readers; `{provider}` is
  /// YouTube, Vimeo or Loom.
  final String playVideo;

  /// What screen readers say for a GIF in the chat, and its label when it fails to load.
  final String gif;

  /// A citation marker in an AI answer whose source is unknown; `{n}` is its number.
  final String citation;

  /// A citation marker in an AI answer, for screen readers; `{n}` is its number and
  /// `{title}` the source's title.
  final String citationWithTitle;

  /// Above the composer when the user tries to attach an 11th file.
  final String attachmentLimit;

  /// Above the composer when the chosen file's type can't be sent.
  final String attachmentUnsupported;

  /// Above the composer when the chosen file is over 10 MB.
  final String attachmentTooLarge;

  /// Above the composer when the app isn't allowed to read the user's photos.
  final String attachmentPermissionDenied;

  /// Above the composer when the photo or file picker fails for another reason.
  final String attachmentPickFailed;

  /// In a survey's optional comment box.
  final String surveyCommentHint;

  /// In the answer box of a survey that asks for words.
  final String surveyAnswerHint;

  /// Under the low end of a 0 to 10 survey scale.
  final String surveyNotLikely;

  /// Under the high end of a 0 to 10 survey scale.
  final String surveyVeryLikely;

  /// A survey score for screen readers; `{n}` is the score and `{total}` the highest.
  final String surveyScore;

  /// After a high star rating, when the survey offers the store page.
  final String surveyStoreTitle;
  final String surveyStoreBody;

  /// The button that opens the app's store page after a high rating.
  final String surveyRateOnStore;

  /// The quiet button that closes an offer.
  final String notNow;

  /// Under an AI agent's confirm card once the user confirmed, while the action runs.
  final String confirmWorking;

  /// Under a confirm card whose action ran.
  final String confirmDone;

  /// Under a confirm card whose action failed.
  final String confirmFailed;

  /// Under a confirm card the user cancelled.
  final String confirmCancelled;

  /// Under a confirm card nobody answered in time.
  final String confirmExpired;

  /// In place of a screen in release builds when the app's SDK key is missing or refused.
  final String supportUnavailable;

  /// The title of the key setup steps, which only debug builds show (for the app's
  /// developers, so translating them is optional).
  final String keySetupTitle;

  /// Over [keySetupSteps], in debug builds.
  final String keySetupHowTo;

  /// How to get an SDK key, one step each, in debug builds.
  final List<String> keySetupSteps;

  /// Under [keySetupSteps], in debug builds.
  final String keySetupDebugOnly;

  /// [surveyScore] for score [n] out of [total].
  String surveyScoreLabel(int n, int total) => surveyScore.replaceAll('{n}', '$n').replaceAll('{total}', '$total');

  /// [version] with [number].
  String versionLabel(String number) => version.replaceAll('{version}', number);

  /// [fromWorkspace] with the workspace's [name].
  String fromWorkspaceLabel(String name) => fromWorkspace.replaceAll('{name}', name);

  /// [aiAnswersRightAway] with the AI agent's [name].
  String aiAnswersNow(String name) => aiAnswersRightAway.replaceAll('{name}', name);

  /// [conversationWith] for the workspace [name], or [support] without one.
  String conversationWithLabel(String name) => name.trim().isEmpty ? support : conversationWith.replaceAll('{name}', name.trim());

  /// [articleCount] (or [articleCountOne]) for [n] articles.
  String articleCountLabel(int n) => n == 1 ? articleCountOne : articleCount.replaceAll('{n}', '$n');

  /// [unreadConversations] for [n] conversations.
  String unreadConversationsLabel(int n) => unreadConversations.replaceAll('{n}', '$n');

  /// [incomingMessage] for a reply from [name].
  String incomingMessageLabel(String name, String message) => incomingMessage.replaceAll('{name}', name).replaceAll('{message}', message);

  /// [typing] for [name].
  String typingLabel(String name) => typing.replaceAll('{name}', name);

  /// [minutesAgo] with [minutes].
  String minutesAgoLabel(int minutes) => minutesAgo.replaceAll('{n}', '$minutes');

  /// [hoursAgo] with [hours].
  String hoursAgoLabel(int hours) => hoursAgo.replaceAll('{n}', '$hours');

  /// The short name of [month] (1 to 12) from [monthsShort].
  String monthShort(int month) {
    const english = Agent44Strings();
    if (month < 1 || month > 12) return '$month';
    return month <= monthsShort.length ? monthsShort[month - 1] : english.monthsShort[month - 1];
  }

  /// [dayMonth] for [day] and [month], or [dayMonthYear] when [year] is given.
  String shortDate(int day, int month, {int? year}) => (year == null ? dayMonth : dayMonthYear)
      .replaceAll('{day}', '$day')
      .replaceAll('{month}', monthShort(month))
      .replaceAll('{year}', '$year');

  /// [ratingStar] for star [n] of [total].
  String ratingStarLabel(int n, {int total = 5}) => ratingStar.replaceAll('{n}', '$n').replaceAll('{total}', '$total');

  /// [emailCaptureSaved], or [emailCaptureSavedConfirmed] when [confirmed], for [email].
  String emailCaptureSavedLabel(String email, {required bool confirmed}) =>
      (confirmed ? emailCaptureSavedConfirmed : emailCaptureSaved).replaceAll('{email}', email);

  /// [playVideo] for [provider].
  String playVideoLabel(String provider) => playVideo.replaceAll('{provider}', provider);

  /// [citationWithTitle] for source [n] and its [title], or [citation] when there's none.
  String citationLabel(int n, {String? title}) =>
      title == null ? citation.replaceAll('{n}', '$n') : citationWithTitle.replaceAll('{n}', '$n').replaceAll('{title}', title);

  String changelogLabel(String label) => switch (label) {
    'new' => labelNew,
    'improved' => labelImproved,
    'fixed' => labelFixed,
    _ => label,
  };
}
