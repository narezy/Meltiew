// Meltiew website: a tiny single-page app on top of the same API the game uses.
const DL_BASE = 'https://github.com/narezy/Meltiew/raw/f9b01de33dbc44d19705f23795ecacee63a2158e/';
const DOWNLOADS = {
  android: DL_BASE + 'meltiew.apk',
  windows: DL_BASE + 'meltiew-windows.zip',
  linux: DL_BASE + 'meltiew-linux.zip',
  macos: DL_BASE + 'meltiew-macos.zip',
  ios: DL_BASE + 'meltiew-ios.ipa',
  vr: DL_BASE + 'meltiew-vr.apk',
};
const DOWNLOAD_URL = DOWNLOADS.android;
const PLATFORMS = [
  ['android', 'Android', 'APK · Android 7+'],
  ['windows', 'Windows', 'ZIP · 64-bit'],
  ['linux', 'Linux', 'ZIP · x86_64'],
  ['macos', 'macOS', 'ZIP · Apple Silicon & Intel · beta'],
  ['ios', 'iPhone / iPad', 'IPA · SideStore / AltStore · iOS 16+ · beta'],
  ['vr', 'Pico / Meta Quest', 'APK · VR · beta'],
];
function myPlatform() {
  const ua = navigator.userAgent.toLowerCase();
  // (a headset's browser says Android too)
  if (ua.includes('oculusbrowser') || ua.includes('quest') || ua.includes('pico')) return 'vr';
  if (ua.includes('android')) return 'android';
  if (ua.includes('windows')) return 'windows';
  // (an iPhone says "like Mac OS X" too)
  if (ua.includes('iphone') || ua.includes('ipad')) return DOWNLOADS.ios ? 'ios' : 'android';
  // (and iPadOS says "Macintosh", but a Mac has no touch screen)
  if (ua.includes('macintosh') && navigator.maxTouchPoints > 1) return 'ios';
  if (ua.includes('macintosh') || ua.includes('mac os x')) return 'macos';
  if (ua.includes('linux') || ua.includes('x11')) return 'linux';
  return 'android';
}
// One big button for the visitor's OS, the other platforms next to it.
function downloadButtons() {
  const mine = myPlatform();
  const sorted = [...PLATFORMS].sort((a, b) => (a[0] === mine ? -1 : b[0] === mine ? 1 : 0));
  return `<div class="dl-grid">${sorted.map(([id, name, note], i) => `
    <a class="btn ${i === 0 ? 'big' : 'ghost'} dl" href="${DOWNLOADS[id]}">
      <span>${esc(t('download_for', name))}</span><small>${note}</small></a>`).join('')}</div>`;
}
const PACKAGE = 'cat.narezany.meltiew';

const T = {
  en: {
    discover: 'Discover', library: 'Saved', recent_places: 'Recent', nav_more: 'More', skip_content: 'Skip to content',
    landing_eyebrow: 'A playground you can make your own', landing_title: 'Play and build with friends.',
    landing_pitch: 'Explore worlds built by players, make a Melly that looks like you, and meet your friends in the same game.',
    landing_browse: 'Explore places', landing_platforms: 'All download options',
    landing_built_in: 'Built-in world', landing_studio_title: 'Build your own world',
    landing_studio_text: 'Build a place, script how it plays, and publish it for friends or everyone.',
    landing_avatar_text: 'Pick your colors, try on clothing and hats, and make your Melly yours.',
    landing_friends_text: 'See who is around, find the place they are playing, and join in.',
    discovery_eyebrow: 'Meltiew worlds', discovery_sub: 'Find somewhere new to play, or pick up where you left off.',
    browse: 'Browse', browse_places: 'Browse places', saved_places: 'Saved places', last_played: 'Played {0}',
    featured_world: 'Start here', sort_places: 'Sort places', sort_default: 'Recommended', sort_saved: 'Recently saved',
    sort_recent: 'Recently played', sort_newest: 'Newest', sort_visited: 'Most visited', sort_liked: 'Most liked',
    active_places: 'Playing now', clear_filters: 'Clear filters', clear_search: 'Clear search', results_count: 'Places: {0}',
    none_saved: 'Nothing saved yet. Bookmark a place to keep it here.',
    none_recent: 'No recent places yet. Play a place to see it here.',
    no_matches: 'No places match these filters.', loading_places: 'Loading places…',
    loading_view: 'Loading…', no_ratings: 'Not rated yet',
    places_error: 'Couldn’t load places.', people_error: 'Couldn’t search for players.', friends_error: 'Couldn’t load friends.',
    retry: 'Try again', bookmark_place: 'Bookmark {0}', save_place: 'Save place', remove_bookmark: 'Remove from saved',
    saved_place_ok: 'Place saved.', removed_place_ok: 'Removed from Saved.', save_place_error: 'Couldn’t update saved places.',
    place_load_error: 'Couldn’t open this page.', place_live: 'Live servers', place_official: 'Meltiew original',
    place_community: 'Player-made place', server_count: 'Servers: {0}', like_place: 'Like', dislike_place: 'Dislike',
    comments_error: 'Couldn’t load comments.',
    copy_link: 'Copy link', copy_link_error: 'Couldn’t copy the link.',
    preview_queued: 'Local play request queued', preview_queued_text: 'This preview won’t open your installed Meltiew app.',
    communities: 'Communities', cm_sub: 'Teams, clubs and studios: chat, roles and places made together', cm_search: 'Search communities',
    cm_mine: 'Yours', cm_popular: 'Popular', cm_found: 'Found', cm_none: 'Nothing here yet. Make the first one!', cm_members: '{0} members',
    cm_create: 'Create', cm_create_for: 'Create for {0}', cm_name: 'Name', cm_desc: 'What is it about?', cm_price: 'A community costs 10 pieces or 100 orbs. You will be its owner.',
    cm_join: 'Join', cm_leave: 'Leave', cm_leave_q: 'Leave the community?', cm_banned: 'You are banned here', cm_channels: 'Channels', cm_people: 'Members', cm_places: 'Places',
    cm_write: 'Message #{0}', cm_join_to_write: 'Join to write here', cm_cant_write: "Your role can't write in this channel", cm_no_messages: 'No messages yet. Say hi!',
    cm_no_places: 'No places yet', cm_by: 'by {0}', cm_bank: 'Bank', cm_bank_about: "Gamepass sales and claimed visit rewards from community places land here. Authorized members manage payouts.", cm_bank_pay: 'Pay out', cm_bank_history: 'History', cm_bank_empty: 'Nothing yet', cm_bank_sale: 'Gamepass sale', cm_bank_to: 'To {0}', cm_bank_paid: 'Paid out', cm_manage_app: 'Roles, channels and settings are in the app: Communities tab.', cm_created: 'Community created!',
    role_Owner: 'Owner', role_Admin: 'Admin', role_Builder: 'Builder', role_Member: 'Member', communities_of: 'Communities',
    home: 'Home', friends: 'Friends', download: 'Download', settings: 'Settings',
    sign_in: 'Sign in', sign_up: 'Sign up', sign_out: 'Sign out',
    gw_title: 'Giveaway', gw_prize: 'Prize', gw_orbs: 'orbs', gw_pieces: 'pieces', gw_enter: 'Take part', gw_in: "You're in", gw_left: 'Ends in', gw_people: 'taking part', gw_won: 'Winner', gw_nobody: 'Nobody took part', gw_need_email: 'One account per network, email required',
    gw_admin: 'Giveaway', gw_name: 'Name', gw_amount: 'How much', gw_until: 'Until', gw_start: 'Start', gw_stop: 'Stop the current one', gw_running: 'Running now:',
    email: 'Email (Gmail, Outlook, iCloud...)', email_code: 'Code from the email', send_code: 'Send code', code_sent: 'Code sent! No email? Check the Spam folder', email_title: 'Email', email_link: 'Link email', email_linked: 'Linked:',
    hero_title: 'Play, dress up and hang out with friends',
    hero_text: 'A playground with slides, trampolines, a hedge maze and parkour above the clouds. Build your Melly, invite friends and join the same server. Up to 10 players per server.',
    get_app: 'Download for Android', apk_note: 'APK · Android 7+',
    f1: 'Your look', f1t: 'Six body parts, any color and hats from cat ears to a crown.',
    f2: 'Friends', f2t: 'Requests, online status and joining a friend in one tap.',
    f3: 'Play from here', f3t: 'Pick a server on the website and the app opens right on it.',
    hi: 'Hi, {0}!', places: 'Places', playground: 'Playground',
    playground_desc: 'Slides, swings, trampolines, a hedge maze, a duck pond and parkour above the clouds.',
    playing_now: '{0} playing now', play: 'Play', new_server: 'New server', servers: 'Servers',
    no_servers: 'No servers yet. Press Play and the first one is yours.', full: 'Full', join: 'Join',
    friends_here: 'Friends here: {0}', friends_online: 'Friends online',
    username: 'Username', password: 'Password', display_name: 'Display name', repeat: 'Repeat password',
    no_account: 'No account yet?', have_account: 'Already have an account?', create: 'Create account',
    passwords_mismatch: "Passwords don't match",
    opening: 'Opening Meltiew...', opening_text: "The game will join that server as soon as it opens. Nothing happened? Install the app first.",
    close: 'Close', search: 'Search players', requests: 'Requests', sent: 'Sent', my_friends: 'My friends',
    no_friends: 'No friends yet. Try the search above!', no_requests: 'No new requests', no_sent: 'No sent requests',
    nobody: 'Nobody found', online: 'Online', offline: 'Offline', playing: 'Playing: {0}',
    add_friend: 'Add friend', remove_friend: 'Remove friend', cancel_request: 'Cancel request', accept: 'Accept',
    decline: 'Decline', block: 'Block', unblock: 'Unblock', request_sent: 'Request sent', now_friends: "You're friends now!",
    friends_count: 'friends', member_since: 'member since', no_bio: 'No bio yet', not_found: 'Player not found',
    language: 'Language', account: 'Account', change_password: 'Change password', current_password: 'Current password',
    new_password: 'New password', saved: 'Saved', edit_in_app: 'Edit your avatar in the app: Avatar tab.',
    download_title: 'Get Meltiew', download_text: 'Android: open the APK and allow installing from your browser if asked. Windows and Linux: unzip and run.',
    server_up: 'Server online', server_down: 'Server offline', signed_out: 'Signed out', sign_in_to_play: 'Sign in to play',
    blocked: 'Blocked', done: 'Done',
    by: 'by', playing_n: '{0} playing', visits_n: '{0} visits', liked: '{0} liked', about: 'About',
    created: 'Created {0}', back: '← Back', play_hint: 'Play puts you on a server with your friends if any are playing.',
    owner: 'OWNER', admin: 'ADMIN', admin_panel: 'Admin', overview: 'Overview', users: 'Users', places_admin: 'Places',
    st_users: 'Accounts', st_new: 'New today', st_active: 'Active today', st_online: 'Online now', st_banned: 'Banned',
    st_servers: 'Servers', st_playing: 'In game', st_uptime: 'Uptime', st_memory: 'Memory',
    announce: 'Announcement to every server', send: 'Send', sent_ok: 'Sent',
    min_version: 'Minimum app version', min_version_hint: 'Older apps are told to update and can\'t play.', apply: 'Apply',
    ban: 'Ban', unban: 'Unban', make_admin: 'Make admin', remove_admin: 'Remove admin', kick: 'Kick', reset_profile: 'Reset profile',
    ban_reason: 'Ban reason (optional)', close_server: 'Close', no_live: 'No live servers', banned_tag: 'BANNED',
    save: 'Save', name_en: 'Name (EN)', name_ru: 'Name (RU)', desc_en: 'Description (EN)', desc_ru: 'Description (RU)',
    download_for: 'Download for {0}', get_windows: 'Windows', get_linux: 'Linux', other_platforms: 'Also on', desktop_note: 'Unzip and run Meltiew. Same account, same friends.',
    ios_note: 'iPhone and iPad: open the .ipa in SideStore or AltStore (iOS 16+, iPhone XS or newer).',
    vr_note: 'VR headsets: install the VR APK from a computer (Pico: copy it over USB and open it in Files; Quest: developer mode and SideQuest). With SteamVR or WiVRn running, the Windows and Linux versions start in VR by themselves.',
    last_seen: 'last seen {0}',
    messages: 'Messages', chats: 'Chats', dm_requests: 'Requests', no_chats: 'No chats yet. Open a profile and say hi!',
    no_dm_requests: 'No message requests', pick_chat: 'Pick a chat on the left', type_message: 'Message...',
    dm_request_from: '{0} wants to chat with you. Accept to reply.', dm_waiting: 'Sent! You can write more once {0} accepts.',
    dm_first: 'Your first message goes as a request. You can write more once they accept.', dm_unavailable: "You can't message this player.",
    you: 'You: ', message: 'Message', report: 'Report', report_title: 'Report {0}', report_reason: 'What happened?',
    r_chat: 'Rude chat or messages', r_name: 'Bad name or bio', r_avatar: 'Inappropriate avatar', r_cheating: 'Cheating', r_other: 'Something else',
    report_details: 'Details (optional)', report_send: 'Send report', reports: 'Reports', no_reports: 'No open reports', resolve: 'Resolve', reported_by: 'from {0}',
    friends_of: 'Friends', friends_hidden: 'Friends list is hidden', friends_online_n: '{0} online of {1}', no_friends_short: 'No friends yet',
    search_places: 'Search places', no_places: 'Nothing found', birthdate: 'Date of birth', birthdate_why: 'We need it to set up chat safety. After one free fix it can only be changed once every 6 months.',
    birthdate_title: 'When is your birthday?', birthdate_set: 'Set date of birth', continue: 'Continue', privacy: 'Privacy', hide_friends: 'Hide my friends list',
    face: 'Face', face_hint: 'Colors and hats are edited in the app. Faces work here too.',
    rules_kid: 'Under 13: chat and messages are turned off.', rules_teen: 'Chat and messages are filtered.',
    rules_older: 'Game chat is filtered, messages are not.', rules_adult: 'No filters.', rules_none: 'Add your date of birth to play and chat.',
    bd_change_free: 'Fix date of birth (one free change)', bd_change: 'Change date of birth', bd_next_change: 'You can change it again on {0}.',
    bd_change_why: 'Pick your real date of birth. After this change the next one is possible in 6 months.',
    search_everything: 'Search players and places', telegram: 'Telegram channel', lang_fallback: "The website isn't translated to this language yet, so it shows English. Places with their own translations will use it.", drag_to_spin: 'Drag to spin', admin_reset_bd: 'Reset birthdate', age_n: '{0} y.o.',
    studio: 'Studio', studio_web_text: 'You build places in the app (the Studio tab, best on a computer). Here you manage them and your images.',
    studio_docs: 'Studio docs', my_places: 'My places', my_images: 'My images', upload: 'Upload',
    studio_line: '{0} visits · {1} playing · edited {2}', no_my_places: 'No places yet. Open Studio in the app and press New place.',
    delete: 'Delete', delete_place_q: 'Delete this place? This can\'t be undone.', delete_image_q: 'Delete this image? Places using it will lose it.',
    asset_usage: '{0} of {1} images, {2} of {3} MB', copy_id: 'Copy ID', copied: 'Copied', no_images: 'No images yet. Upload a PNG or JPG up to 2 MB.',
    image_too_big: 'The image is bigger than 2 MB', uploaded: 'Uploaded',
    cancel: 'Cancel',
    my_sounds: 'My sounds', sound_usage: '{0} of {1} sounds, {2} of {3} MB', no_sounds: 'No sounds yet. Upload an OGG, MP3 or WAV.',
    sound_too_big: 'The sound is bigger than 3 MB', delete_sound_q: 'Delete this sound? Places using it will lose it.',
    my_animations: 'My animations', no_animations: 'No animations yet. They are recorded in the app, in Studio.',
    anim_line: '{0} s · {1}', anim_loop: 'loops', anim_once: 'plays once', delete_animation_q: 'Delete this animation? Places using it will lose it.',
    my_clothing: 'My clothes', cl_template: 'Template', cl_new: 'Make one', no_clothing: 'Nothing made yet.',
    cl_hint: 'Paint the template in any program and load the PNG back: 1024x768, the torso, arms and legs unfolded.',
    cl_name: 'Name', cl_price_field: 'Price in pieces (0 is free)', cl_pay_orbs: 'Pay with orbs',
    cl_make_cost: 'Making one costs 10 pieces or 100 orbs. It sells for pieces, and 95% of that is yours.',
    cl_publish: 'Publish', cl_made: 'Published', cl_price_n: '{0} pieces', cl_sales: 'sold {0}',
    cl_set_price: 'Price', cl_price_ask: 'Price in pieces, 0 for free', delete_clothing_q: 'Take this off sale? People who bought it stop wearing it.',
    vis_private: 'Only me', vis_friends: 'Friends', vis_public: 'Everyone', who_can_play: 'Who can play', comments_on: 'Comments',
    your_place: 'Your place', edit_in_studio: 'To change the place itself, open it in Studio in the app.', visits_30: 'Visits, last 30 days',
    st_visits: 'Visits', st_players: 'Players', st_returning: 'Came back', st_playtime: 'Total playtime', st_session: 'Average session', st_now: 'Playing now',
    no_description: 'No description yet.', updated: 'updated {0}', places_of: 'Places',
    comments: 'Comments', comments_off: 'The author turned comments off.', comment_placeholder: 'Say something nice about this place',
    comments_too_young: 'Comments open up at 13.', no_comments: 'No comments yet. Be the first!', load_more: 'Show more', delete_comment_q: 'Delete this comment?',
    report_place: 'Report this place', report_comment: 'Report this comment', r_place: 'Inappropriate place', r_comment: 'Rude or spam comment',
    report_about_place: 'Place:', report_open_place: 'Open the place',
    doc_start: 'Getting started', doc_scripting: 'Scripting', doc_ui: 'User interface', doc_strings: 'Translations', doc_melt: 'The .melt file', doc_classes: 'Class reference',
    place_name: 'Name', place_description: 'Description', translations: 'Translations', add_language: '+ Add a language',
    no_translations: 'No translations yet: everyone sees the texts above.', max_players: 'Max players per server (up to 30)',
    covers: 'Covers', cover_wide: 'Wide 16:9', cover_square: 'Icon 1:1', stats: 'Stats', bad_image: 'That image did not work',
  },
  ru: {
    discover: 'Обзор', library: 'Сохранённые', recent_places: 'Недавние', nav_more: 'Ещё', skip_content: 'К содержимому',
    landing_eyebrow: 'Мир, который можно сделать своим', landing_title: 'Играй и создавай с друзьями.',
    landing_pitch: 'Исследуй миры других игроков, создай свою Melly и встречайся с друзьями в одной игре.',
    landing_browse: 'Смотреть плейсы', landing_platforms: 'Все варианты скачивания',
    landing_built_in: 'Официальный мир', landing_studio_title: 'Построй свой мир',
    landing_studio_text: 'Построй плейс, напиши скрипты и опубликуй его для друзей или для всех.',
    landing_avatar_text: 'Выбери цвета, примерь одежду и шапки и создай свою Melly.',
    landing_friends_text: 'Узнай, кто в сети и где играет, и присоединяйся к друзьям.',
    discovery_eyebrow: 'Миры Meltiew', discovery_sub: 'Найди новый плейс или продолжи с того места, где остановился.',
    browse: 'Обзор', browse_places: 'Обзор плейсов', saved_places: 'Сохранённые плейсы', last_played: 'Играли {0}',
    featured_world: 'Начни здесь', sort_places: 'Сортировка плейсов', sort_default: 'Рекомендуемые', sort_saved: 'Сохранены недавно',
    sort_recent: 'Играли недавно', sort_newest: 'Сначала новые', sort_visited: 'Больше посещений', sort_liked: 'Больше лайков',
    active_places: 'Сейчас играют', clear_filters: 'Сбросить фильтры', clear_search: 'Очистить поиск', results_count: 'Плейсов: {0}',
    none_saved: 'Пока ничего не сохранено. Добавь плейс в закладки, чтобы найти его здесь.',
    none_recent: 'Недавних плейсов пока нет. Сыграй, чтобы плейс появился здесь.',
    no_matches: 'Нет плейсов, подходящих под эти фильтры.', loading_places: 'Загружаем плейсы…',
    loading_view: 'Загрузка…', no_ratings: 'Пока без оценок',
    places_error: 'Не удалось загрузить плейсы.', people_error: 'Не удалось найти игроков.', friends_error: 'Не удалось загрузить друзей.',
    retry: 'Попробовать снова', bookmark_place: 'Закладка: {0}', save_place: 'Сохранить плейс', remove_bookmark: 'Убрать из сохранённых',
    saved_place_ok: 'Плейс сохранён.', removed_place_ok: 'Убрано из сохранённых.', save_place_error: 'Не удалось обновить сохранённые плейсы.',
    place_load_error: 'Не удалось открыть страницу.', place_live: 'Активные серверы', place_official: 'Официальный мир Meltiew',
    place_community: 'Плейс игроков', server_count: 'Серверов: {0}', like_place: 'Нравится', dislike_place: 'Не нравится',
    comments_error: 'Не удалось загрузить комментарии.',
    copy_link: 'Скопировать ссылку', copy_link_error: 'Не удалось скопировать ссылку.',
    preview_queued: 'Локальный запуск в очереди', preview_queued_text: 'Предпросмотр не откроет установленное приложение Meltiew.',
    communities: 'Сообщества', cm_sub: 'Команды, клубы и студии: чаты, роли и совместные плейсы', cm_search: 'Поиск сообществ',
    cm_mine: 'Твои', cm_popular: 'Популярные', cm_found: 'Найдено', cm_none: 'Пока пусто. Создай первое!', cm_members: 'Участников: {0}',
    cm_create: 'Создать', cm_create_for: 'Создать за {0}', cm_name: 'Название', cm_desc: 'О чём оно?', cm_price: 'Сообщество стоит 10 кусочков или 100 опыта. Ты станешь его владельцем.',
    cm_join: 'Вступить', cm_leave: 'Выйти', cm_leave_q: 'Выйти из сообщества?', cm_banned: 'Ты тут забанен', cm_channels: 'Каналы', cm_people: 'Участники', cm_places: 'Плейсы',
    cm_write: 'Написать в #{0}', cm_join_to_write: 'Вступи, чтобы писать', cm_cant_write: 'Твоей роли нельзя писать в этот канал', cm_no_messages: 'Сообщений пока нет. Поздоровайся!',
    cm_no_places: 'Плейсов пока нет', cm_by: 'создатель {0}', cm_bank: 'Банк', cm_bank_about: 'Сюда поступают Кусочки от продаж геймпассов и полученных наград за посещения плейсов сообщества. Выплатами управляют участники с правом доступа к банку.', cm_bank_pay: 'Выплатить', cm_bank_history: 'История', cm_bank_empty: 'Пока пусто', cm_bank_sale: 'Продажа геймпасса', cm_bank_to: 'Игроку {0}', cm_bank_paid: 'Выплачено', cm_manage_app: 'Роли, каналы и настройки: в приложении, вкладка «Сообщества».', cm_created: 'Сообщество создано!',
    role_Owner: 'Владелец', role_Admin: 'Админ', role_Builder: 'Строитель', role_Member: 'Участник', communities_of: 'Сообщества',
    home: 'Главная', friends: 'Друзья', download: 'Скачать', settings: 'Настройки',
    sign_in: 'Войти', sign_up: 'Регистрация', sign_out: 'Выйти',
    gw_title: 'Розыгрыш', gw_prize: 'Приз', gw_orbs: 'орбов', gw_pieces: 'кусочков', gw_enter: 'Участвовать', gw_in: 'Ты участвуешь', gw_left: 'До конца', gw_people: 'участвуют', gw_won: 'Победитель', gw_nobody: 'Никто не участвовал', gw_need_email: 'Один аккаунт с одной сети, нужна почта',
    gw_admin: 'Розыгрыш', gw_name: 'Название', gw_amount: 'Сколько', gw_until: 'До', gw_start: 'Запустить', gw_stop: 'Остановить текущий', gw_running: 'Сейчас идёт:',
    email: 'Почта (Gmail, Яндекс, Mail.ru...)', email_code: 'Код из письма', send_code: 'Прислать код', code_sent: 'Код отправлен! Нет письма? Загляни в папку «Спам»', email_title: 'Почта', email_link: 'Привязать почту', email_linked: 'Привязана:',
    hero_title: 'Играй, наряжайся и тусуйся с друзьями',
    hero_text: 'Площадка с горками, батутами, лабиринтом и паркуром над облаками. Собери свою Melly, позови друзей и заходите на один сервер. До 10 человек на сервер.',
    get_app: 'Скачать для Android', apk_note: 'APK · Android 7 и новее',
    f1: 'Свой образ', f1t: 'Шесть частей тела, любой цвет и шапки: от кошачьих ушек до короны.',
    f2: 'Друзья', f2t: 'Заявки, статус онлайн и вход к другу в одно касание.',
    f3: 'Играй отсюда', f3t: 'Выбери сервер на сайте, и приложение откроется сразу на нём.',
    hi: 'Привет, {0}!', places: 'Плейсы', playground: 'Детская площадка',
    playground_desc: 'Горки, качели, батуты, лабиринт, утиный пруд и паркур над облаками.',
    playing_now: 'Сейчас играют: {0}', play: 'Играть', new_server: 'Новый сервер', servers: 'Серверы',
    no_servers: 'Пока ни одного сервера. Жми «Играть», и первый будет твоим.', full: 'Полный', join: 'Войти',
    friends_here: 'Здесь друзья: {0}', friends_online: 'Друзья онлайн',
    username: 'Логин', password: 'Пароль', display_name: 'Ник', repeat: 'Повтори пароль',
    no_account: 'Нет аккаунта?', have_account: 'Уже есть аккаунт?', create: 'Создать аккаунт',
    passwords_mismatch: 'Пароли не совпадают',
    opening: 'Открываем Meltiew...', opening_text: 'Игра зайдёт на этот сервер, как только откроется. Ничего не произошло? Сначала установи приложение.',
    close: 'Закрыть', search: 'Поиск игроков', requests: 'Заявки', sent: 'Отправленные', my_friends: 'Мои друзья',
    no_friends: 'Пока друзей нет. Попробуй поиск сверху!', no_requests: 'Новых заявок нет', no_sent: 'Нет отправленных заявок',
    nobody: 'Никого не нашли', online: 'В сети', offline: 'Не в сети', playing: 'Играет: {0}',
    add_friend: 'Добавить в друзья', remove_friend: 'Удалить из друзей', cancel_request: 'Отменить заявку', accept: 'Принять',
    decline: 'Отклонить', block: 'Заблокировать', unblock: 'Разблокировать', request_sent: 'Заявка отправлена', now_friends: 'Вы теперь друзья!',
    friends_count: 'друзей', member_since: 'с нами с', no_bio: 'Пока ничего о себе не рассказал(а)', not_found: 'Игрок не найден',
    language: 'Язык', account: 'Аккаунт', change_password: 'Сменить пароль', current_password: 'Текущий пароль',
    new_password: 'Новый пароль', saved: 'Сохранено', edit_in_app: 'Образ редактируется в приложении, вкладка «Аватар».',
    download_title: 'Скачать Meltiew', download_text: 'Android: открой APK и разреши установку из браузера, если спросит. Windows и Linux: распакуй и запусти.',
    server_up: 'Сервер онлайн', server_down: 'Сервер недоступен', signed_out: 'Ты вышел(ла)', sign_in_to_play: 'Войди, чтобы играть',
    blocked: 'Заблокирован', done: 'Готово',
    by: 'от', playing_n: 'играют: {0}', visits_n: 'посещений: {0}', liked: '{0} лайков', about: 'Описание',
    created: 'Создан {0}', back: '← Назад', play_hint: '«Играть» закинет тебя на сервер к друзьям, если они играют.',
    owner: 'ОВНЕР', admin: 'АДМИН', admin_panel: 'Админка', overview: 'Обзор', users: 'Игроки', places_admin: 'Плейсы',
    st_users: 'Аккаунтов', st_new: 'Новых за сутки', st_active: 'Активных за сутки', st_online: 'Онлайн', st_banned: 'Забанено',
    st_servers: 'Серверов', st_playing: 'В игре', st_uptime: 'Аптайм', st_memory: 'Память',
    announce: 'Объявление на все серверы', send: 'Отправить', sent_ok: 'Отправлено',
    min_version: 'Минимальная версия приложения', min_version_hint: 'Старые версии попросит обновиться и не пустит в игру.', apply: 'Применить',
    ban: 'Забанить', unban: 'Разбанить', make_admin: 'Сделать админом', remove_admin: 'Снять админку', kick: 'Кикнуть', reset_profile: 'Сбросить профиль',
    ban_reason: 'Причина бана (необязательно)', close_server: 'Закрыть', no_live: 'Живых серверов нет', banned_tag: 'БАН',
    save: 'Сохранить', name_en: 'Название (EN)', name_ru: 'Название (RU)', desc_en: 'Описание (EN)', desc_ru: 'Описание (RU)',
    download_for: 'Скачать для {0}', get_windows: 'Windows', get_linux: 'Linux', other_platforms: 'Ещё есть под', desktop_note: 'Распакуй и запусти Meltiew. Тот же аккаунт, те же друзья.',
    ios_note: 'iPhone и iPad: открой .ipa в SideStore или AltStore (iOS 16+, iPhone XS и новее).',
    vr_note: 'ВР-шлемы: поставь ВР-APK с компьютера (Pico: скинь по USB и открой в «Файлах»; Quest: режим разработчика и SideQuest). Если запущен SteamVR или WiVRn, версии для Windows и Linux сами запускаются в ВР.',
    last_seen: 'был(а) {0}',
    messages: 'Сообщения', chats: 'Чаты', dm_requests: 'Запросы', no_chats: 'Чатов пока нет. Открой чей-нибудь профиль и напиши!',
    no_dm_requests: 'Запросов на переписку нет', pick_chat: 'Выбери чат слева', type_message: 'Сообщение...',
    dm_request_from: '{0} хочет с тобой переписываться. Прими, чтобы ответить.', dm_waiting: 'Отправлено! Дальше писать можно, когда {0} примет запрос.',
    dm_first: 'Первое сообщение уйдёт как запрос. Дальше можно будет писать, когда его примут.', dm_unavailable: 'Этому игроку писать нельзя.',
    you: 'Ты: ', message: 'Написать', report: 'Пожаловаться', report_title: 'Жалоба на {0}', report_reason: 'Что случилось?',
    r_chat: 'Грубит в чате или личке', r_name: 'Плохой ник или описание', r_avatar: 'Неприличный аватар', r_cheating: 'Читерит', r_other: 'Другое',
    report_details: 'Подробности (необязательно)', report_send: 'Отправить жалобу', reports: 'Жалобы', no_reports: 'Открытых жалоб нет', resolve: 'Закрыть', reported_by: 'от {0}',
    friends_of: 'Друзья', friends_hidden: 'Список друзей скрыт', friends_online_n: 'в сети {0} из {1}', no_friends_short: 'Друзей пока нет',
    search_places: 'Поиск плейсов', no_places: 'Ничего не нашли', birthdate: 'Дата рождения', birthdate_why: 'Нужна, чтобы настроить безопасность чата. После одного бесплатного исправления менять можно раз в полгода.',
    birthdate_title: 'Когда у тебя день рождения?', birthdate_set: 'Указать дату рождения', continue: 'Продолжить', privacy: 'Приватность', hide_friends: 'Скрыть мой список друзей',
    face: 'Лицо', face_hint: 'Цвета и шапки меняются в приложении. А лицо можно и тут.',
    rules_kid: 'До 13 лет чат и личные сообщения выключены.', rules_teen: 'Чат и личные сообщения фильтруются.',
    rules_older: 'Игровой чат фильтруется, личные сообщения нет.', rules_adult: 'Без фильтров.', rules_none: 'Укажи дату рождения, чтобы играть и общаться.',
    bd_change_free: 'Исправить дату рождения (одна бесплатная смена)', bd_change: 'Сменить дату рождения', bd_next_change: 'Снова сменить можно будет {0}.',
    bd_change_why: 'Выбери настоящую дату рождения. После этой смены следующая будет доступна через полгода.',
    search_everything: 'Поиск игроков и плейсов', telegram: 'Телеграм-канал', lang_fallback: 'Сайт пока не переведён на этот язык, поэтому он на английском. Плейсы со своими переводами будут на нём.', drag_to_spin: 'Потяни, чтобы покрутить', admin_reset_bd: 'Сбросить дату рождения', age_n: '{0} лет',
    studio: 'Студия', studio_web_text: 'Плейсы строятся в приложении (вкладка Студия, лучше с компьютера). Здесь ими и картинками можно управлять.',
    studio_docs: 'Документация студии', my_places: 'Мои плейсы', my_images: 'Мои картинки', upload: 'Загрузить',
    studio_line: '{0} визитов · {1} играют · изменён {2}', no_my_places: 'Плейсов пока нет. Открой Студию в приложении и нажми «Новый плейс».',
    delete: 'Удалить', delete_place_q: 'Удалить плейс? Вернуть не получится.', delete_image_q: 'Удалить картинку? Плейсы, где она стоит, её потеряют.',
    asset_usage: '{0} из {1} картинок, {2} из {3} МБ', copy_id: 'Копировать ID', copied: 'Скопировано', no_images: 'Картинок пока нет. Загрузи PNG или JPG до 2 МБ.',
    image_too_big: 'Картинка больше 2 МБ', uploaded: 'Загружено',
    cancel: 'Отмена',
    my_sounds: 'Мои звуки', sound_usage: '{0} из {1} звуков, {2} из {3} МБ', no_sounds: 'Звуков пока нет. Загрузи OGG, MP3 или WAV.',
    sound_too_big: 'Звук больше 3 МБ', delete_sound_q: 'Удалить звук? У плейсов, где он стоит, он пропадёт.',
    my_animations: 'Мои анимации', no_animations: 'Анимаций пока нет. Их записывают в приложении, в Студии.',
    anim_line: '{0} с · {1}', anim_loop: 'зациклена', anim_once: 'один раз', delete_animation_q: 'Удалить анимацию? У плейсов, где она стоит, она пропадёт.',
    my_clothing: 'Моя одежда', cl_template: 'Шаблон', cl_new: 'Сделать', no_clothing: 'Пока ничего не сделано.',
    cl_hint: 'Разрисуй шаблон в любой программе и загрузи PNG обратно: 1024x768, торс, руки и ноги в развёртке.',
    cl_name: 'Название', cl_price_field: 'Цена в кусочках (0 — бесплатно)', cl_pay_orbs: 'Заплатить опытом',
    cl_make_cost: 'Изготовление стоит 10 кусочков или 100 опыта. Продаётся за кусочки, 95% цены твои.',
    cl_publish: 'Выложить', cl_made: 'Выложено', cl_price_n: '{0} кусочков', cl_sales: 'продано {0}',
    cl_set_price: 'Цена', cl_price_ask: 'Цена в кусочках, 0 — бесплатно', delete_clothing_q: 'Снять с продажи? У тех, кто купил, одежда снимется.',
    vis_private: 'Только я', vis_friends: 'Друзья', vis_public: 'Все', who_can_play: 'Кто может играть', comments_on: 'Комментарии',
    your_place: 'Твой плейс', edit_in_studio: 'Сам плейс меняется в Студии в приложении.', visits_30: 'Визиты за 30 дней',
    st_visits: 'Визиты', st_players: 'Игроки', st_returning: 'Вернулись', st_playtime: 'Всего наиграно', st_session: 'Средняя сессия', st_now: 'Играют сейчас',
    no_description: 'Описания пока нет.', updated: 'обновлён {0}', places_of: 'Плейсы',
    comments: 'Комментарии', comments_off: 'Автор выключил комментарии.', comment_placeholder: 'Скажи что-нибудь хорошее про плейс',
    comments_too_young: 'Комментарии доступны с 13 лет.', no_comments: 'Комментариев пока нет. Будь первым!', load_more: 'Показать ещё', delete_comment_q: 'Удалить комментарий?',
    report_place: 'Пожаловаться на плейс', report_comment: 'Пожаловаться на комментарий', r_place: 'Неприемлемый плейс', r_comment: 'Грубость или спам',
    report_about_place: 'Плейс:', report_open_place: 'Открыть плейс',
    doc_start: 'С чего начать', doc_scripting: 'Скрипты', doc_ui: 'Интерфейс', doc_strings: 'Переводы', doc_melt: 'Файл .melt', doc_classes: 'Справочник классов',
    place_name: 'Название', place_description: 'Описание', translations: 'Переводы', add_language: '+ Добавить язык',
    no_translations: 'Переводов пока нет: все видят тексты выше.', max_players: 'Максимум игроков на сервере (до 30)',
    covers: 'Обложки', cover_wide: 'Широкая 16:9', cover_square: 'Иконка 1:1', stats: 'Статистика', bad_image: 'Картинка не подошла',
  },
};

// English by default; the EN/RU switch in the header is remembered.
const LANG_CODES = new Set((window.LANGUAGES || []).map(([c]) => c));
// First visit follows the browser language; the interface falls back to English past EN/RU.
const firstLang = () => {
  const nav = (navigator.language || 'en').slice(0, 2).toLowerCase();
  return LANG_CODES.has(nav) ? nav : 'en';
};
const state = {
  lang: LANG_CODES.has(localStorage.getItem('lang')) ? localStorage.getItem('lang') : firstLang(),
  token: localStorage.getItem('token') || '',
  me: null,
};

const $ = (sel, root = document) => root.querySelector(sel);
const t = (key, ...args) => (T[state.lang]?.[key] ?? SHOP_T[state.lang]?.[key] ?? T.en[key] ?? SHOP_T.en[key] ?? key).replace(/\{(\d)\}/g, (_, i) => args[i]);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const field = (o, key) => (state.lang === 'ru' && o[key + '_ru']) || o[key] || '';
const badge = (u) => (u && (u.role === 'owner' || u.role === 'admin') ? `<span class="badge ${u.role}">${t(u.role)}</span>` : '');
const THUMB = '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" style="vertical-align:-4px"><path d="M3 11h4v10H3zM7 11l4-7.5 2 .5.5 5H20l1 2-2 9-1.5 1H7"/></svg>';
const THUMB_DOWN = THUMB.replace('style="', 'style="transform:scaleY(-1);');
const membershipMark = (u) => u?.meltiew_plus === true
  ? `<span class="membership-mark" role="img" aria-label="${esc(t('plus_badge'))}" title="${esc(t('plus_badge'))}">M+</span>` : '';
const nickHtml = (u) => `${membershipMark(u)}${esc(u?.display_name)}`;
const nameHtml = (u) => `${nickHtml(u)}${badge(u)}`;
const isStaff = () => state.me && (state.me.role === 'owner' || state.me.role === 'admin');
const ago = (ms) => {
  const m = Math.round((Date.now() - ms) / 60000);
  if (m < 2) return state.lang === 'ru' ? 'только что' : 'just now';
  if (m < 60) return state.lang === 'ru' ? `${m} мин назад` : `${m} min ago`;
  const h = Math.round(m / 60);
  if (h < 48) return state.lang === 'ru' ? `${h} ч назад` : `${h} h ago`;
  return new Date(ms).toLocaleDateString(state.lang === 'ru' ? 'ru-RU' : 'en-US');
};
const bust = (u, cls = '') => `<img class="bust ${cls}" alt="" loading="lazy" src="/api/avatar/${u.id}.png?v=${esc(u.render || '0')}">`;

async function api(method, path, body, signal) {
  const token = state.token;
  const res = await fetch(path, {
    method, signal,
    headers: {
      'content-type': 'application/json',
      'x-lang': state.lang,
      'x-client': 'web',
      ...(token ? { authorization: 'Bearer ' + token } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  let data = {};
  try { data = await res.json(); } catch {}
  if (res.status === 401 && token && token === state.token && path !== '/api/login') {
    state.token = ''; state.me = null; localStorage.removeItem('token');
  }
  if (!res.ok) {
    const error = new Error(data.message || res.statusText || String(res.status));
    error.status = res.status;
    throw error;
  }
  return data;
}

function toast(text, kind = 'ok') {
  const el = document.createElement('div');
  el.className = 'toast ' + kind;
  el.setAttribute('role', kind === 'error' ? 'alert' : 'status');
  el.textContent = text;
  document.body.appendChild(el);
  setTimeout(() => el.remove(), 2800);
}

function status(u) {
  if (u.playing) return `<span class="pill"><i class="dot play"></i>${esc(t('playing', field(u.playing, 'server_name')))}</span>`;
  return `<span class="pill"><i class="dot ${u.online ? 'on' : ''}"></i>${t(u.online ? 'online' : 'offline')}</span>`;
}

// --- launching the game -----------------------------------------------------

async function launch(server = 'auto', game = 'playground') {
  if (!state.me) return go('/login');
  if (!(await askBirthdate(true))) return;
  try {
    await api('POST', '/api/launch', { server, game });
  } catch (e) {
    return toast(e.message, 'error');
  }
  if (['localhost', '127.0.0.1', '[::1]'].includes(location.hostname)) {
    const preview = modal(`<h3>${t('preview_queued')}</h3><p class="muted">${t('preview_queued_text')}</p><button class="btn" data-close>${t('close')}</button>`);
    $('button', preview)?.focus();
    return;
  }
  const isAndroid = /android/i.test(navigator.userAgent);
  const fallback = encodeURIComponent(location.origin + '/download');
  // The link carries where to go, so the app can show "Joining..." the moment it opens.
  const q = `server=${encodeURIComponent(server)}&game=${encodeURIComponent(game)}`;
  const url = isAndroid
    ? `intent://play?${q}#Intent;scheme=meltiew;package=${PACKAGE};S.browser_fallback_url=${fallback};end`
    : `meltiew://play?${q}`;
  modal(`<h3>${t('opening')}</h3><p class="muted">${t('opening_text')}</p>
    <div class="row"><a class="btn ghost grow" href="/download" data-link>${t('download')}</a><button class="btn grow" data-close>${t('close')}</button></div>`);
  location.href = url;
}

function modal(html) {
  const bg = document.createElement('div');
  bg.className = 'modal-bg';
  bg.innerHTML = `<div class="card modal stack">${html}</div>`;
  bg.addEventListener('click', (e) => { if (e.target === bg || e.target.hasAttribute('data-close')) bg.remove(); });
  document.body.appendChild(bg);
  return bg;
}

// --- chrome -----------------------------------------------------------------

const ICONS = {
  discover: '<circle cx="12" cy="12" r="8.5"/><path d="m15.3 8.7-2 4.6-4.6 2 2-4.6z"/>',
  bookmark: '<path d="M6 4.5h12v15l-6-4-6 4z"/>',
  history: '<path d="M4 13a8 8 0 1 0 2.2-6.1L3 10m0-5v5h5m4-2v4l3 2"/>',
  search: '<circle cx="10.5" cy="10.5" r="5.8"/><path d="m15 15 4.5 4.5"/>',
  close: '<path d="m6 6 12 12M18 6 6 18"/>',
  more: '<path d="M4 12h.01M12 12h.01M20 12h.01" stroke-width="3.1"/>',
  arrow: '<path d="M5 12h14m-6-6 6 6-6 6"/>',
  back: '<path d="M19 12H5m6-6-6 6 6 6"/>',
  play: '<path d="m8 5 11 7-11 7z" fill="currentColor"/>',
  link: '<path d="m9 15 6-6m-5 8-2 2a3.5 3.5 0 0 1-5-5l4-4a3.5 3.5 0 0 1 5 0m0 4a3.5 3.5 0 0 0 5 0l4-4a3.5 3.5 0 0 0-5-5l-2 2"/>',
  home: '<path d="M4 11.5 12 5l8 6.5V20a1 1 0 0 1-1 1h-4.5v-5.5h-5V21H5a1 1 0 0 1-1-1z"/>',
  friends: '<circle cx="9" cy="8.5" r="3.3"/><path d="M3.5 19.5c.6-3.3 2.8-5 5.5-5s4.9 1.7 5.5 5"/><circle cx="16.5" cy="9.5" r="2.6"/><path d="M16.5 14.4c2.2 0 3.7 1.4 4.1 4"/>',
  messages: '<path d="M4.5 5.5h15a1 1 0 0 1 1 1v9.5a1 1 0 0 1-1 1H10l-4.5 3.5V17h-1a1 1 0 0 1-1-1V6.5a1 1 0 0 1 1-1z"/>',
  download: '<path d="M12 4v11M7 10.5l5 5 5-5M5 20h14"/>',
  settings: '<circle cx="12" cy="12" r="3"/><path d="M12 3v2.5M12 18.5V21M3 12h2.5M18.5 12H21M5.6 5.6l1.8 1.8M16.6 16.6l1.8 1.8M5.6 18.4l1.8-1.8M16.6 7.4l1.8-1.8"/>',
  admin_panel: '<path d="M12 3.5 19 6v5.5c0 4.4-3 7.7-7 9-4-1.3-7-4.6-7-9V6z"/>',
  send: '<path d="M4 12 20 4l-4.5 16-3.5-6.5z"/>',
  telegram: '<path d="M20.5 4.5 3.5 11l5.5 2 2 6 3-4 5 3.5z"/>',
  studio: '<path d="M8.5 7 3.5 12l5 5M15.5 7l5 5-5 5M13.5 4.5l-3 15"/>',
  shop: '<path d="M5 8h14l-1.2 11.2a1 1 0 0 1-1 .8H7.2a1 1 0 0 1-1-.8zM9 8V6.5a3 3 0 0 1 6 0V8"/>',
  communities: '<circle cx="12" cy="7.5" r="3"/><path d="M7 19c.4-3 2.4-4.8 5-4.8s4.6 1.8 5 4.8"/><circle cx="5" cy="10" r="2.2"/><path d="M2 18c.3-2 1.4-3.3 3-3.5"/><circle cx="19" cy="10" r="2.2"/><path d="M22 18c-.3-2-1.4-3.3-3-3.5"/>',
};
const icon = (name, size = 22) => `<svg class="ic" aria-hidden="true" focusable="false" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">${ICONS[name] || ''}</svg>`;
const TELEGRAM = 'https://t.me/meltiew';

// Unread messages and friend requests, shown as badges in the navigation.
const counts = { friends: 0, messages: 0, social: 0 };
function paintBadges() {
  document.querySelectorAll('[data-count]').forEach((el) => {
    const n = counts[el.dataset.count] || 0;
    el.textContent = n > 99 ? '99+' : n;
    el.hidden = n === 0;
  });
}
async function pollCounts() {
  if (!state.me) return;
  const token = state.token;
  try {
    const n = await api('GET', '/api/notifications');
    if (token !== state.token) return;
    counts.friends = n.friend_requests;
    counts.messages = n.dm_unread + n.dm_requests;
    counts.social = counts.friends + counts.messages;
    counts.support = n.support_open || 0;
    paintBadges();
  } catch {}
}
setInterval(pollCounts, 15000);

function renderNav(path) {
  const account = !!state.me;
  const desktop = [['/discover', 'discover'], ['/shop', 'shop'], ...(account ? [['/friends', 'friends'], ['/communities', 'communities'], ['/studio', 'studio']] : [['/plus', 'plus_title'], ['/docs/studio', 'studio_docs'], ['/download', 'download']])];
  const mobile = [['/discover', 'discover'], ['/shop', 'shop'], ...(account ? [['/friends', 'friends'], ['/studio', 'studio']] : [['/download', 'download']])];
  const extra = [['/download', 'download'], ...(account ? [['/plus', 'plus_title'], ['/settings', 'settings'], ['/docs/studio', 'studio_docs']] : []), ...(isStaff() ? [['/admin', 'admin_panel']] : [])];
  const phoneExtra = [...desktop.filter(([href]) => !mobile.some(([shown]) => shown === href)), ...extra.filter(([href]) => !mobile.some(([shown]) => shown === href))];
  const on = (href) => {
    if (href === '/discover') return (account && path === '/') || path === '/discover' || path.startsWith('/place/');
    if (href === '/friends') return path.startsWith('/friends') || path.startsWith('/messages');
    if (href === '/studio') return path === '/studio';
    if (href === '/docs/studio') return path.startsWith('/docs/studio');
    if (href === '/communities') return path === '/communities' || path.startsWith('/c/');
    if (href === '/shop') return path.startsWith('/shop') || path.startsWith('/quests');
    if (href === '/plus') return path === '/plus' || path === '/wallet';
    return path === href;
  };
  const navLabel = (key) => key === 'studio_docs' ? icon('studio', 18) : icon(key, 18);
  const count = (key) => key === 'friends' ? '<b class="count" data-count="social" hidden></b>'
    : key === 'admin_panel' ? '<b class="count" data-count="support" hidden></b>' : '';
  const link = ([href, key], withIcon = false) => `<a href="${href}" data-link${on(href) ? ' class="on" aria-current="page"' : ''}>
    ${withIcon ? navLabel(key) : ''}<span>${t(key)}</span>${count(key)}</a>`;
  const more = (links) => `<details class="nav-more${links.some(([href]) => on(href)) ? ' is-active' : ''}">
    <summary>${icon('more', 20)}<span>${t('nav_more')}</span></summary>
    <div class="nav-more-links">${links.map((item) => link(item, true)).join('')}</div>
  </details>`;
  const brand = `<a class="brand" href="/" data-link aria-label="Meltiew"><img src="/img/logo.svg" alt="" width="38" height="38"><span>meltiew</span></a>`;
  $('#nav').innerHTML = `${brand}<div class="nav-links">${desktop.map((item) => link(item)).join('')}${account ? more(extra) : ''}</div>
    <div class="nav-right">
      <select class="lang" id="langsel" aria-label="${t('language')}">${(window.LANGUAGES || [['en', 'English']]).map(([c, n]) => `<option value="${c}" ${state.lang === c ? 'selected' : ''}>${esc(n)}</option>`).join('')}</select>
      ${walletChip()}
      ${account
        ? `<a class="me-chip" href="/u/${encodeURIComponent(state.me.username)}" data-link aria-label="${esc(state.me.meltiew_plus === true ? t('plus_badge') + ': ' + state.me.display_name : state.me.display_name)}">${bust(state.me)}<span>${nameHtml(state.me)}</span></a>`
        : `<a class="btn small" href="/login" data-link>${t('sign_in')}</a>`}
    </div>`;
  $('#langsel').addEventListener('change', (e) => setLang(e.target.value));
  $('#tabbar').innerHTML = mobile.map((item) => link(item, true)).join('') + (phoneExtra.length ? more(phoneExtra) : '');
  paintBadges();
  $('#skip-content').textContent = t('skip_content');
  $('#footer').innerHTML = `<div class="footer-inner">
    ${brand}
    <div class="footer-links">
      <a href="/terms" data-link>${t('terms')}</a><a href="/privacy" data-link>${t('privacy_policy')}</a>
      <a href="/support" data-link>${t('support')}</a><a href="/download" data-link>${t('download')}</a>
      <a href="https://t.me/meltiew" target="_blank" rel="noopener">Telegram</a>
      <a href="https://github.com/narezy/Meltiew" target="_blank" rel="noopener">GitHub</a>
    </div></div>`;
}

// Asks once per visit for a date of birth when the account has none. Resolves true once it's set.
function askBirthdate(force = false, changing = false) {
  if (!state.me || (state.me.birthdate && !changing)) return Promise.resolve(true);
  if (!force && sessionStorage.getItem('bd_asked')) return Promise.resolve(false);
  sessionStorage.setItem('bd_asked', '1');
  return new Promise((resolve) => {
    const bg = modal(`<h3>${t('birthdate_title')}</h3><p class="muted" style="margin:0">${t(changing ? 'bd_change_why' : 'birthdate_why')}</p>
      <form class="stack" id="bdf"><input type="date" name="bd" required max="${new Date().toISOString().slice(0, 10)}">
      <div class="error"></div><button class="btn">${t('continue')}</button></form>`);
    const done = (ok) => { bg.remove(); resolve(ok); };
    bg.addEventListener('click', (e) => { if (e.target === bg) resolve(false); });
    $('#bdf', bg).addEventListener('submit', async (e) => {
      e.preventDefault();
      try {
        const r = await api('PATCH', '/api/me', { birthdate: e.target.bd.value });
        state.me = r.user || { ...state.me, birthdate: e.target.bd.value };
        done(true);
      } catch (err) { $('.error', bg).textContent = err.message; }
    });
  });
}

// Pages register timers here; they are cleared when the route changes.
let cleanups = [];
let viewRevision = 0;
const onLeave = (fn, root) => root && !root.isConnected ? fn() : cleanups.push(fn);

let discoverBack = '/discover';

function loginForCurrentPage() {
  sessionStorage.setItem('after_login', location.pathname + location.search + location.hash);
  return go('/login', { replace: true });
}

function bookmarkButton(place, labeled = false) {
  return `<button type="button" class="${labeled ? 'btn ghost place-save' : 'bookmark-button'}" data-bookmark
    aria-label="${esc(t('bookmark_place', field(place, 'name')))}" aria-pressed="${!!place.saved}"
    title="${t(place.saved ? 'remove_bookmark' : 'save_place')}">${icon('bookmark', 20)}${labeled ? `<span>${t(place.saved ? 'saved' : 'save_place')}</span>` : ''}</button>`;
}

function bindBookmark(button, place, changed) {
  button.addEventListener('click', async () => {
    const token = state.token;
    button.disabled = true;
    try {
      const result = await api(place.saved ? 'DELETE' : 'PUT', `/api/places/${encodeURIComponent(place.id)}/saved`);
      if (state.token !== token) return;
      place.saved = result.saved === true;
      if (!button.isConnected) return;
      button.setAttribute('aria-pressed', String(place.saved));
      button.title = t(place.saved ? 'remove_bookmark' : 'save_place');
      const label = $('span', button);
      if (label) label.textContent = t(place.saved ? 'saved' : 'save_place');
      changed?.(place);
      toast(t(place.saved ? 'saved_place_ok' : 'removed_place_ok'));
    } catch (e) {
      if (!button.isConnected) return;
      if (!state.me) return loginForCurrentPage();
      toast(e.message || t('save_place_error'), 'error');
    } finally { button.disabled = false; }
  });
}

async function discoveryPage(root) {
  if (!state.me) return loginForCurrentPage();
  root.dataset.view = 'discover';
  const qs = new URLSearchParams(location.search);
  const tabs = { browse: 'browse', saved: 'library', recent: 'recent_places' };
  const views = { browse: 'browse_places', saved: 'saved_places', recent: 'recent_places' };
  const view = Object.hasOwn(tabs, qs.get('view')) ? qs.get('view') : 'browse';
  const isBrowse = view === 'browse';
  const sorts = { default: isBrowse ? 'sort_default' : view === 'saved' ? 'sort_saved' : 'sort_recent', newest: 'sort_newest', visited: 'sort_visited', liked: 'sort_liked' };
  const routes = { browse: '/api/places', saved: '/api/me/saved', recent: '/api/me/recent' };
  const stateUrl = () => {
    const filters = new URLSearchParams();
    if (view !== 'browse') filters.set('view', view);
    if (search.value.trim()) filters.set('q', search.value.trim());
    if (sort.value !== 'default') filters.set('sort', sort.value);
    if (active.checked) filters.set('active', '1');
    return location.pathname + (filters.size ? '?' + filters : '');
  };
  root.innerHTML = `<section class="discover-hero">
      <div><p class="eyebrow">${t('discovery_eyebrow')}</p><h1>${t('discover')}</h1><p>${t('discovery_sub')}</p></div>
      <a class="discover-feature" href="/place/playground" data-link><img src="/img/cover_square.png" width="72" height="72" alt="">
        <span><span class="eyebrow">${t('featured_world')}</span><strong>${t('playground')}</strong></span>${icon('arrow', 20)}</a>
    </section>
    <section class="catalog" aria-labelledby="catalog-title">
      <div class="catalog-tools">
        <nav class="browse-tabs" aria-label="${t('browse_places')}">
          ${Object.entries(tabs).map(([id, label]) => `<a href="/discover${id === 'browse' ? '' : '?view=' + id}" data-link${view === id ? ' aria-current="page"' : ''}>
            ${icon(id === 'browse' ? 'discover' : id === 'saved' ? 'bookmark' : 'history', 18)}${t(label)}</a>`).join('')}
        </nav>
        <form class="catalog-filters" role="search">
          <div class="catalog-search">
            ${icon('search', 20)}<label class="sr-only" for="catalog-query">${t(isBrowse ? 'search_everything' : 'search_places')}</label>
            <input id="catalog-query" name="q" type="search" maxlength="40" autocomplete="off" placeholder="${t(isBrowse ? 'search_everything' : 'search_places')}">
            <button type="button" class="search-clear" title="${t('clear_search')}" aria-label="${t('clear_search')}" hidden>${icon('close', 18)}</button>
          </div>
          <label class="sr-only" for="catalog-sort">${t('sort_places')}</label>
          <select id="catalog-sort" name="sort">
            ${Object.entries(sorts).map(([id, label]) => `<option value="${id}">${t(label)}</option>`).join('')}
          </select>
          <label class="catalog-active"><input name="active" type="checkbox">${t('active_places')}</label>
        </form>
      </div>
      <div class="catalog-heading"><h2 id="catalog-title">${t(views[view])}</h2><p class="muted" id="catalog-status" role="status"></p></div>
      <div id="catalog-results" aria-busy="true"></div>
      <div id="catalog-people"></div>
    </section>
    <section class="discover-friends" id="catalog-friends" aria-label="${t('friends')}"></section>`;
  const form = $('.catalog-filters', root);
  const search = form.elements.q;
  const sort = form.elements.sort;
  const active = form.elements.active;
  const clear = $('.search-clear', form);
  const results = $('#catalog-results', root);
  const status = $('#catalog-status', root);
  const people = $('#catalog-people', root);
  const friendsOut = $('#catalog-friends', root);
  search.value = (qs.get('q') || '').slice(0, 40);
  sort.value = Object.hasOwn(sorts, qs.get('sort')) ? qs.get('sort') : 'default';
  active.checked = qs.get('active') === '1';

  let timer = 0;
  let controller;
  let fetched = null;
  let collection = null;
  const friendsController = new AbortController();
  const noAccount = () => !state.me && root.isConnected;
  const syncState = () => {
    clear.hidden = !search.value;
    discoverBack = stateUrl();
    if (discoverBack !== location.pathname + location.search) history.replaceState(history.state, '', discoverBack);
  };
  const clearFilters = () => {
    search.value = '';
    active.checked = false;
    sort.value = 'default';
    search.focus();
    load();
  };
  const emptyResults = (key, action = '') => `<div class="catalog-message"><p>${t(key)}</p>${action}</div>`;
  const draw = () => {
    if (!root.isConnected || !fetched) return;
    const query = search.value.trim().toLocaleLowerCase();
    const list = fetched.filter((p) => (!active.checked || p.playing > 0) && (isBrowse || !query ||
      [field(p, 'name'), field(p, 'description'), p.author?.display_name, p.community?.name].some((s) => String(s || '').toLocaleLowerCase().includes(query))));
    const compare = {
      newest: (a, b) => b.created_at - a.created_at,
      visited: (a, b) => b.visits - a.visits,
      liked: (a, b) => b.likes - a.likes,
    }[sort.value];
    if (compare) list.sort(compare);
    status.textContent = t('results_count', list.length.toLocaleString(state.lang));
    results.setAttribute('aria-busy', 'false');
    if (!list.length) {
      const filtered = query || active.checked;
      const key = filtered ? 'no_matches' : view === 'saved' ? 'none_saved' : view === 'recent' ? 'none_recent' : 'no_places';
      results.innerHTML = emptyResults(key, filtered ? `<button type="button" class="btn small ghost" data-clear>${t('clear_filters')}</button>` : !isBrowse ? `<a class="btn small ghost" href="/discover" data-link>${t('browse_places')}</a>` : '');
      $('[data-clear]', results)?.addEventListener('click', clearFilters);
      return;
    }
    results.innerHTML = `<div class="places discover-grid">${list.map((p) => `<article class="discover-tile">${placeCard(p)}${bookmarkButton(p)}</article>`).join('')}</div>`;
    results.querySelectorAll('[data-bookmark]').forEach((button, i) => bindBookmark(button, list[i], (place) => {
      if (view !== 'saved' || place.saved) return;
      fetched = fetched.filter((p) => p.id !== place.id);
      collection = fetched;
      draw();
      const targets = results.querySelectorAll('[data-bookmark]');
      (targets[Math.min(i, targets.length - 1)] || $('a,button', results) || search).focus();
    }));
  };

  function prepare() {
    clearTimeout(timer);
    controller?.abort();
    syncState();
    fetched = null;
    results.setAttribute('aria-busy', 'true');
    status.textContent = t('loading_places');
    people.replaceChildren();
    results.innerHTML = '<div class="places discover-grid" aria-hidden="true">' +
      '<div class="card place-card skel-card"><i class="skel"></i><i class="skel"></i><i class="skel"></i></div>'.repeat(3) + '</div>';
  }

  async function load() {
    prepare();
    const current = new AbortController();
    controller = current;
    const query = search.value.trim();
    const path = routes[view] + (isBrowse && query ? '?q=' + encodeURIComponent(query) : '');
    if (isBrowse && query.length >= 2) {
      api('GET', '/api/users/search?q=' + encodeURIComponent(query), null, current.signal).then(({ users }) => {
        if (!root.isConnected || current.signal.aborted) return;
        people.innerHTML = users.length ? `<h3>${t('users')}</h3><div class="carousel">${users.map((u) =>
          friendChip(u.relation === 'friends' ? u : { ...u, playing: null })).join('')}</div>` : '';
      }).catch(() => {
        if (root.isConnected && !current.signal.aborted) people.textContent = t('people_error');
      });
    }
    try {
      const places = collection || (await api('GET', path, null, current.signal)).places;
      if (!root.isConnected || current.signal.aborted) return;
      if (!isBrowse) collection = places;
      fetched = places;
      draw();
    } catch {
      if (!root.isConnected || current.signal.aborted) return;
      if (noAccount()) return loginForCurrentPage();
      status.textContent = '';
      results.setAttribute('aria-busy', 'false');
      results.innerHTML = emptyResults('places_error', `<button type="button" class="btn small ghost">${t('retry')}</button>`);
      $('button', results).addEventListener('click', load);
    }
  }

  const loadFriends = async () => {
    try {
      const { friends } = await api('GET', '/api/friends', null, friendsController.signal);
      if (!root.isConnected) return;
      friendsOut.innerHTML = `<div class="catalog-heading"><h2>${t('friends')}</h2><a class="subtle-link" href="/friends" data-link>${t('my_friends')} ${icon('arrow', 15)}</a></div>
        ${friends.length ? `<div class="carousel">${sortFriends(friends).map(friendChip).join('')}</div>` : `<p class="muted">${t('no_friends_short')}</p>`}`;
    } catch {
      if (root.isConnected && !friendsController.signal.aborted) friendsOut.textContent = t('friends_error');
    }
  };
  search.addEventListener('input', () => { prepare(); timer = setTimeout(load, 260); });
  form.addEventListener('submit', (e) => { e.preventDefault(); load(); });
  clear.addEventListener('click', () => { search.value = ''; search.focus(); load(); });
  [sort, active].forEach((el) => el.addEventListener('change', () => { syncState(); draw(); }));
  loadFriends();
  onLeave(() => {
    clearTimeout(timer);
    controller?.abort();
    friendsController.abort();
  });
  await load();
}


// --- pages ------------------------------------------------------------------

const pages = {
  '/'(root) { return state.me ? discoveryPage(root) : landing(root); },
  '/discover': discoveryPage,

  '/download'(root) {
    root.innerHTML = `<div class="hero"><div>
        <h1>${t('download_title')}</h1><p>${t('download_text')}</p>
        ${downloadButtons()}
        <p class="muted">${t('desktop_note')}<br>${t('ios_note')}<br>${t('vr_note')}</p></div>
        <img class="cover" src="/img/cover.png" alt=""></div>`;
  },

  '/login'(root) { authPage(root, 'login'); },
  '/register'(root) { authPage(root, 'register'); },

  async '/friends'(root) {
    if (!state.me) return go('/login');
    root.innerHTML = `${socialHeader('friends')}
      <input id="q" placeholder="${t('search')}" autocomplete="off">
      <div class="tabs" style="margin:16px 0">${['friends', 'incoming', 'outgoing'].map((k, i) => `<button data-tab="${k}" class="${i === 0 ? 'on' : ''}">${t(['my_friends', 'requests', 'sent'][i])}</button>`).join('')}</div>
      <div class="stack" id="list">${'<div class="card row"><i class="skel" style="width:52px;height:52px;border-radius:50%"></i><span class="grow stack" style="gap:8px"><i class="skel" style="width:40%"></i><i class="skel" style="width:25%"></i></span></div>'.repeat(4)}</div>`;
    let data = await api('GET', '/api/friends');
    let tab = 'friends';
    const actions = (u) => (tab === 'incoming'
      ? `<button class="btn small mint" data-fr="/api/friends/accept" data-uid="${u.id}">${t('accept')}</button><button class="btn small ghost" data-fr="/api/friends/remove" data-uid="${u.id}">${t('decline')}</button>`
      : tab === 'outgoing' ? `<button class="btn small ghost" data-fr="/api/friends/remove" data-uid="${u.id}">${t('cancel_request')}</button>` : '');
    const draw = (items, emptyKey, plain = false) => {
      $('#list').innerHTML = items.length ? items.map((u) => userRow(u, plain ? '' : actions(u))).join('') : `<div class="empty">${t(emptyKey)}</div>`;
      $('#list').querySelectorAll('[data-fr]').forEach((b) => b.addEventListener('click', async () => {
        b.disabled = true;
        try {
          await api('POST', b.dataset.fr, { user_id: Number(b.dataset.uid) });
          data = await api('GET', '/api/friends');
          show();
          pollCounts();
        } catch (e) { toast(e.message, 'error'); b.disabled = false; }
      }));
    };
    const show = () => draw(data[tab], { friends: 'no_friends', incoming: 'no_requests', outgoing: 'no_sent' }[tab]);
    root.querySelectorAll('[data-tab]').forEach((b) => b.addEventListener('click', () => {
      tab = b.dataset.tab;
      root.querySelectorAll('[data-tab]').forEach((x) => x.classList.toggle('on', x === b));
      $('#q').value = '';
      show();
    }));
    let timer;
    $('#q').addEventListener('input', () => {
      clearTimeout(timer);
      timer = setTimeout(async () => {
        const q = $('#q').value.trim();
        if (q.length < 2) return show();
        const r = await api('GET', '/api/users/search?q=' + encodeURIComponent(q));
        draw(r.users, 'nobody', true);
      }, 300);
    });
    root.addEventListener('refresh', async () => { data = await api('GET', '/api/friends'); show(); });
    show();
  },

  async '/settings'(root) {
    if (!state.me) return go('/login');
    const me = state.me;
    const rules = me.rules || {};
    const rulesKey = !me.birthdate ? 'rules_none' : !rules.chat ? 'rules_kid' : rules.filter_dm ? 'rules_teen' : rules.filter_chat ? 'rules_older' : 'rules_adult';
    root.innerHTML = `<h1>${t('settings')}</h1><div class="grid2">
      <div class="card stack"><h3>${t('language')}</h3>
        <select id="langsel2">${(window.LANGUAGES || []).map(([c, n]) => `<option value="${c}" ${state.lang === c ? 'selected' : ''}>${esc(n)}</option>`).join('')}</select>
        ${state.lang !== 'en' && state.lang !== 'ru' ? `<span class="muted">${t('lang_fallback')}</span>` : ''}</div>
      <div class="card stack"><h3>${t('privacy')}</h3>
        <label class="switch"><input type="checkbox" id="hf" ${me.hide_friends ? 'checked' : ''}><i></i>${t('hide_friends')}</label>
        <div><span class="muted">${t('birthdate')}:</span> ${me.birthdate
          ? `<b>${esc(new Date(me.birthdate + 'T00:00').toLocaleDateString(state.lang === 'ru' ? 'ru-RU' : 'en-US'))}</b>`
          : `<button class="btn small" id="setbd">${t('birthdate_set')}</button>`}</div>
        ${me.birthdate && me.birthdate_change?.can ? `<button class="btn small ghost" id="changebd">${t(me.birthdate_change.free ? 'bd_change_free' : 'bd_change')}</button>` : ''}
        ${me.birthdate && !me.birthdate_change?.can && me.birthdate_change?.next_at ? `<span class="muted" style="font-size:14px">${esc(t('bd_next_change', new Date(me.birthdate_change.next_at).toLocaleDateString(state.lang === 'ru' ? 'ru-RU' : 'en-US')))}</span>` : ''}
        <span class="muted">${t(rulesKey)}</span></div>
      <div class="card stack" style="grid-column:1/-1"><h3>${t('face')}</h3><span class="muted">${t('face_hint')} <a href="/shop" data-link>${t('shop')} →</a></span>
        <div class="faces">${Object.entries(FACE_SLUGS).filter(([id]) => (me.owned?.faces || [':D', ':)']).includes(id) || me.face === id).map(([id, slug]) => `<button class="face ${me.face === id ? 'on' : ''}" data-face="${esc(id)}" title="${esc(id)}"><img src="/img/faces/${slug}.png" alt="${esc(id)}"></button>`).join('')}</div></div>
      <form class="card stack" id="em"><h3>${t('email_title')}</h3>
        ${me.email ? `<div><span class="muted">${t('email_linked')}</span> <b>${esc(me.email)}</b></div>` : `${emailFields()}<div class="error"></div><button class="btn ghost">${t('email_link')}</button>`}</form>
      <form class="card stack" id="pw"><h3>${t('change_password')}</h3>
        <input type="password" name="old" placeholder="${t('current_password')}" required>
        <input type="password" name="new" placeholder="${t('new_password')}" minlength="6" required>
        <div class="error"></div><button class="btn ghost">${t('change_password')}</button>
        <button type="button" class="btn danger" id="logout">${t('sign_out')}</button></form>
      <a class="card stack tg" href="${TELEGRAM}" target="_blank" rel="noopener"><h3>${icon('telegram')} ${t('telegram')}</h3><span class="muted">t.me/meltiew</span></a></div>`;
    $('#langsel2').addEventListener('change', (e) => setLang(e.target.value));
    const patch = async (body) => {
      try { const r = await api('PATCH', '/api/me', body); state.me = r.user; toast(t('saved')); return true; }
      catch (e) { toast(e.message, 'error'); return false; }
    };
    $('#hf').addEventListener('change', (e) => patch({ hide_friends: e.target.checked }));
    if (!me.email) {
      wireSendCode($('#em'), 'link');
      $('#em').addEventListener('submit', async (e) => {
        e.preventDefault();
        try {
          const r = await api('POST', '/api/me/email', { email: e.target.email.value, code: e.target.code.value });
          state.me = r.user; toast(t('saved')); render();
        } catch (ex) { $('.error', e.target).textContent = ex.message; }
      });
    }
    $('#setbd')?.addEventListener('click', async () => { if (await askBirthdate(true)) render(); });
    $('#changebd')?.addEventListener('click', async () => { if (await askBirthdate(true, true)) render(); });
    root.querySelectorAll('[data-face]').forEach((b) => b.addEventListener('click', async () => {
      if (!(await patch({ face: b.dataset.face }))) return;
      root.querySelectorAll('[data-face]').forEach((x) => x.classList.toggle('on', x === b));
      try { await uploadMyBust(); renderNav(location.pathname); } catch (e) { console.warn('bust render failed', e); }
    }));
    $('#pw').addEventListener('submit', async (e) => {
      e.preventDefault();
      const f = new FormData(e.target);
      try {
        await api('POST', '/api/me/password', { old_password: f.get('old'), new_password: f.get('new') });
        e.target.reset();
        toast(t('saved'));
      } catch (err) { $('.error', e.target).textContent = err.message; }
    });
    $('#logout').addEventListener('click', async () => {
      try { await api('POST', '/api/logout'); } catch {}
      state.token = ''; state.me = null; localStorage.removeItem('token');
      toast(t('signed_out'));
      go('/');
    });
  },
};

function landing(root) {
  root.dataset.view = 'landing';
  const platform = PLATFORMS.find(([id]) => id === myPlatform()) || PLATFORMS[0];
  const features = [
    ['landing_studio_title', 'landing_studio_text', '/docs/studio', 'studio_docs'],
    ['f1', 'landing_avatar_text', '/shop', 'shop'],
    ['friends', 'landing_friends_text', '/discover', 'landing_browse'],
  ];
  root.innerHTML = `<section class="landing-hero">
      <div class="landing-copy">
        <h1>${t('landing_title')}</h1>
        <p class="landing-lede">${t('landing_pitch')}</p>
        <div class="hero-actions">
          <a class="btn big" href="/discover" data-link>${icon('discover', 20)}${t('landing_browse')}</a>
          <a class="btn big ghost" href="${DOWNLOADS[platform[0]]}">${icon('download', 20)}${esc(t('download_for', platform[1]))}</a>
        </div>
        <a class="subtle-link" href="/download" data-link>${t('landing_platforms')} ${icon('arrow', 15)}</a>
      </div>
      <figure class="landing-visual">
        <img src="/img/cover.png" width="800" height="450" alt="" fetchpriority="high">
        <figcaption><span><strong>${t('playground')}</strong><span class="landing-caption">${t('landing_built_in')}</span></span>
          <a class="round-link" href="/place/playground" data-link aria-label="${t('playground')}">${icon('arrow')}</a></figcaption>
      </figure>
    </section>
    <section class="landing-tracks" aria-label="${t('landing_browse')}">
      ${features.map(([title, copy, href, link]) => `<article class="landing-track">
        <h2>${t(title)}</h2><p>${t(copy)}</p>
        <a class="subtle-link" href="${href}" data-link>${t(link)} ${icon('arrow', 16)}</a></article>`).join('')}
    </section>
    <div class="landing-status" id="srv" role="status"></div>`;
  const status = $('#srv', root);
  api('GET', '/api/health').then(() => { status.innerHTML = `<i class="dot on"></i> ${t('server_up')}`; })
    .catch(() => { status.innerHTML = `<i class="dot"></i> ${t('server_down')}`; });
}

// Email + code (+ "send code"): signing up, or linking an email in settings.
function emailFields() {
  return `<div class="row" style="gap:8px"><input name="email" type="email" class="grow" placeholder="${t('email')}" autocomplete="email" required>
      <button type="button" class="btn small ghost" data-send-code>${t('send_code')}</button></div>
    <input name="code" inputmode="numeric" maxlength="6" placeholder="${t('email_code')}" autocomplete="one-time-code" required>`;
}

function wireSendCode(form, purpose) {
  const btn = $('[data-send-code]', form);
  btn.addEventListener('click', async () => {
    const err = $('.error', form);
    btn.disabled = true;
    try {
      await api('POST', '/api/email/code', { email: form.email.value, purpose });
      err.textContent = '';
      toast(t('code_sent'));
      form.code.focus();
      let s = 60;
      const tick = setInterval(() => {
        btn.textContent = --s > 0 ? String(s) : t('send_code');
        if (s <= 0) { clearInterval(tick); btn.disabled = false; }
      }, 1000);
    } catch (ex) { err.textContent = ex.message; btn.disabled = false; }
  });
}

function authPage(root, mode) {
  const reg = mode === 'register';
  root.innerHTML = `<div style="display:grid;place-items:center;min-height:60vh"><form class="card modal stack" id="auth">
    <h3 style="font-size:28px">${t(reg ? 'sign_up' : 'sign_in')}</h3>
    <input name="username" placeholder="${t('username')}" autocomplete="username" required>
    ${reg ? `<input name="display_name" placeholder="${t('display_name')}">` : ''}
    <input name="password" type="password" placeholder="${t('password')}" autocomplete="${reg ? 'new-password' : 'current-password'}" required>
    ${reg ? `<input name="password2" type="password" placeholder="${t('repeat')}" required>
      <label class="muted">${t('birthdate')}<input name="birthdate" type="date" required max="${new Date().toISOString().slice(0, 10)}"></label>
      <span class="muted" style="font-size:13px;margin-top:-6px">${t('birthdate_why')}</span>
      ${emailFields()}` : ''}
    <div class="error"></div>
    <button class="btn big">${t(reg ? 'create' : 'sign_in')}</button>
    <p class="muted" style="margin:0;text-align:center">${t(reg ? 'have_account' : 'no_account')} <a href="${reg ? '/login' : '/register'}" data-link style="color:var(--accent)">${t(reg ? 'sign_in' : 'sign_up')}</a></p>
  </form></div>`;
  if (reg) wireSendCode($('#auth'), 'register');
  $('#auth').addEventListener('submit', async (e) => {
    e.preventDefault();
    const f = Object.fromEntries(new FormData(e.target));
    const err = $('.error', e.target);
    if (reg && f.password !== f.password2) return (err.textContent = t('passwords_mismatch'));
    try {
      const r = await api('POST', reg ? '/api/register' : '/api/login', f);
      state.token = r.token; state.me = r.user; localStorage.setItem('token', r.token);
      const after = sessionStorage.getItem('after_login') || '/';
      sessionStorage.removeItem('after_login');
      go(after, { replace: true });
    } catch (ex) { err.textContent = ex.message; }
  });
}

// `actions`: extra buttons, e.g. accepting or declining a friend request.
function userRow(u, actions = '') {
  return `<div class="card row user-row">${bust(u)}
    <div class="grow"><a href="/u/${encodeURIComponent(u.username)}" data-link><b>${nameHtml(u)}</b> <span class="muted">@${esc(u.username)}</span></a><div style="margin-top:6px">${status(u)}</div></div>
    ${u.playing ? `<button class="btn small mint" data-play="${esc(u.playing.server_id)}" data-game="${esc(u.playing.game)}">${t('join')}</button>` : ''}
    ${actions || `<a class="btn small ghost" href="/u/${encodeURIComponent(u.username)}" data-link>›</a>`}</div>`;
}

async function profilePage(root, username) {
  if (!state.me) { sessionStorage.setItem('after_login', location.pathname); return go('/login'); }
  let u;
  try { u = (await api('GET', '/api/users/' + encodeURIComponent(username))).user; }
  catch { root.innerHTML = `<div class="empty">${t('not_found')}</div>`; return; }
  const me = u.id === state.me.id;
  const joined = new Date(u.created_at).toLocaleDateString(state.lang === 'ru' ? 'ru-RU' : 'en-US');
  const rel = u.relation || 'none';
  const friendBtn = me || rel === 'blocked' ? '' : {
    friends: `<button class="btn ghost" data-act="/api/friends/remove">${t('remove_friend')}</button>`,
    outgoing: `<button class="btn ghost" data-act="/api/friends/remove">${t('cancel_request')}</button>`,
    incoming: `<button class="btn mint" data-act="/api/friends/accept">${t('accept')}</button>`,
    none: `<button class="btn" data-act="/api/friends/request">${t('add_friend')}</button>`,
  }[rel];
  const msgBtn = me || rel === 'blocked' ? '' : `<button class="btn ghost" id="dm">${icon('messages', 20)}${t('message')}</button>`;
  const more = me ? '' : `<div class="row more">
    <button class="link" id="report">${t('report')}</button>
    <button class="link ${rel === 'blocked' ? '' : 'danger'}" data-act="${rel === 'blocked' ? '/api/blocks/remove' : '/api/blocks/add'}">${t(rel === 'blocked' ? 'unblock' : 'block')}</button></div>`;
  root.innerHTML = `<div class="card profile">
    <div class="stage" id="stage" title="${esc(t('drag_to_spin'))}">${bust(u, 'big')}</div>
    <div><h1 style="margin-bottom:4px">${nameHtml(u)}</h1><div class="muted">@${esc(u.username)}</div>
      <div style="margin-top:12px">${status(u)}</div>
      <p>${u.bio ? esc(u.bio) : `<span class="muted">${t('no_bio')}</span>`}</p>
      <div class="stats"><div><b>${u.friends}</b><span class="muted">${t('friends_count')}</span></div><div><b>${joined}</b><span class="muted">${t('member_since')}</span></div></div>
      <div class="row" style="flex-wrap:wrap">${u.playing && !me ? `<button class="btn mint" data-play="${esc(u.playing.server_id)}" data-game="${esc(u.playing.game)}">${t('join')}</button>` : ''}${friendBtn}${msgBtn}</div>
      ${more}
      ${me ? `<p class="muted">${t('edit_in_app')}</p>` : ''}
    </div></div>
    <div class="tabs" id="ptabs" style="margin-top:24px"><button class="on" data-ptab="main">${t('profile_tab')}</button><button data-ptab="badges">${t('badges')} <span id="pbcount"></span></button></div>
    <div id="ptab-main">${(u.communities || []).length ? `<h2>${t('communities_of')}</h2><div class="row" style="flex-wrap:wrap;margin-bottom:10px">${u.communities.map((c) => `<a class="cm-chip" href="/c/${c.id}" data-link>${emblem(c, 30)}<b>${esc(c.name)}</b></a>`).join('')}</div>` : ''}<div id="pplaces"></div>
    <h2>${t('friends_of')}</h2><div id="pf"><div class="loader"><i></i></div></div></div>
    <div id="ptab-badges" hidden><div class="loader"><i></i></div></div>`;
  mellyViewer($('#stage'), u);
  // Badges from places, in their own tab.
  root.querySelectorAll('[data-ptab]').forEach((b) => b.addEventListener('click', () => {
    root.querySelectorAll('[data-ptab]').forEach((x) => x.classList.toggle('on', x === b));
    $('#ptab-main').hidden = b.dataset.ptab !== 'main';
    $('#ptab-badges').hidden = b.dataset.ptab !== 'badges';
  }));
  api('GET', `/api/users/${encodeURIComponent(u.username)}/badges`).then((r) => {
    const box = $('#ptab-badges');
    if (!box) return;
    $('#pbcount').textContent = r.badges.length ? `· ${r.badges.length}` : '';
    box.innerHTML = r.badges.length ? `<div class="badges">${r.badges.map((b) => badgeTile(b, true)).join('')}</div>` : `<div class="empty">${t('no_badges_user')}</div>`;
  }).catch(() => {});
  api('GET', `/api/users/${encodeURIComponent(u.username)}/places`).then((r) => {
    const box = $('#pplaces');
    if (box && r.places.length) box.innerHTML = `<h2>${t('places_of')}</h2><div class="places" style="margin-bottom:10px">${r.places.map(placeCard).join('')}</div>`;
  }).catch(() => {});
  api('GET', `/api/users/${encodeURIComponent(u.username)}/friends`).then((r) => {
    const box = $('#pf');
    if (!box) return;
    if (r.hidden) box.innerHTML = `<div class="empty">${t('friends_hidden')}</div>`;
    else if (!r.friends.length) box.innerHTML = `<div class="empty">${t('no_friends_short')}</div>`;
    else box.innerHTML = `<div class="carousel wrap">${r.friends.map(friendChip).join('')}</div>`;
  }).catch(() => {});
  $('#dm')?.addEventListener('click', () => { state.dmOpen = u; go('/friends/chats'); });
  $('#report')?.addEventListener('click', () => reportDialog(u));
  root.querySelectorAll('[data-act]').forEach((b) => b.addEventListener('click', async () => {
    try {
      const r = await api('POST', b.dataset.act, { user_id: u.id });
      toast({ friends: t('now_friends'), outgoing: t('request_sent'), blocked: t('blocked') }[r.relation] || t('done'));
      profilePage(root, username);
    } catch (e) { toast(e.message, 'error'); }
  }));
}

// A player, or with `about` = { place_id } / { comment_id } their place or comment.
function reportDialog(u, about = {}) {
  const reasons = about.place_id ? ['place', 'name', 'other'] : about.comment_id ? ['comment', 'chat', 'other'] : ['chat', 'name', 'avatar', 'cheating', 'other'];
  const title = about.place_id ? t('report_place') : about.comment_id ? t('report_comment') : t('report_title', u.display_name);
  const bg = modal(`<h3>${esc(title)}</h3>
    <form class="stack" id="rep"><span class="muted">${t('report_reason')}</span>
      <div class="stack" style="gap:6px">${reasons.map((r, i) => `<label class="radio"><input type="radio" name="reason" value="${r}" ${i === 0 ? 'checked' : ''}>${t('r_' + r)}</label>`).join('')}</div>
      <input name="details" maxlength="300" placeholder="${t('report_details')}">
      <div class="row"><button type="button" class="btn ghost grow" data-close>${t('close')}</button><button class="btn danger grow">${t('report_send')}</button></div></form>`);
  $('#rep', bg).addEventListener('submit', async (e) => {
    e.preventDefault();
    const f = Object.fromEntries(new FormData(e.target));
    try { const r = await api('POST', '/api/report', { user_id: u.id, ...about, ...f }); toast(r.message || t('done')); bg.remove(); }
    catch (err) { toast(err.message, 'error'); }
  });
}

// --- 3D Melly ------------------------------------------------------------------

const FACE_SLUGS = {
  ':D': 'grin', ':)': 'smile', ':3': 'cat', ':P': 'tongue', ';)': 'wink', ':O': 'wow', xD: 'xd', 'B)': 'cool',
  '^_^': 'happy', owo: 'owo', uwu: 'uwu', '>_<': 'squint', 'T_T': 'cry', '-_-': 'meh', ':|': 'flat', '<3': 'love', '>:)': 'evil',
};
const BODY_PARTS = ['torso', 'head', 'arm_l', 'arm_r', 'leg_l', 'leg_r'];
const DEFAULT_COLORS = { torso: '#baa4e2', head: '#f5f1ec', arm_l: '#f5f1ec', arm_r: '#f5f1ec', leg_l: '#302d38', leg_r: '#302d38' };

let threeLibs = null;
async function loadThree() {
  if (!threeLibs) {
    threeLibs = Promise.all([import('three'), import('three/addons/loaders/GLTFLoader.js')])
      .then(([THREE, { GLTFLoader }]) => ({ THREE, GLTFLoader }));
  }
  return threeLibs;
}

// Hats, ported from client/scripts/avatar/hats.gd. Built in melly.glb units relative to the
// Head bone: the head box spans x ±0.69, z ±0.67 and y 0..1.33 above the bone.
// Accessories come from the server's catalog: primitives placed on a bone, the same
// data the app builds from (units: melly.glb model units, +Y up, +Z front).
let accessoryCatalog = null;
async function loadAccessories() {
  accessoryCatalog ??= api('GET', '/api/accessories').catch(() => ({ items: [] }));
  return accessoryCatalog;
}

function buildAccessory(THREE, def) {
  const D = Math.PI / 180;
  const mats = new Map();
  const mat = (p) => {
    const key = [p.color, p.rough, p.metal, p.glow].join('|');
    if (!mats.has(key)) {
      const glow = p.glow || 0;
      mats.set(key, new THREE.MeshStandardMaterial({
        color: p.color || '#ffffff', roughness: p.rough ?? 0.7, metalness: p.metal ?? 0,
        emissive: glow ? p.color : 0x000000, emissiveIntensity: glow * 0.6,
      }));
    }
    return mats.get(key);
  };
  const place = (o, p) => {
    const [x, y, z] = p.pos || [0, 0, 0];
    const [rx, ry, rz] = p.rot || [0, 0, 0];
    o.position.set(x, y, z);
    o.rotation.set(rx * D, ry * D, rz * D, 'YXZ'); // Godot's rotation order
  };
  // Godot primitives: prism with the apex on top, ellipsoid spheres, Y-axis tori.
  const geo = (p) => {
    switch (p.shape) {
      case 'box': return new THREE.BoxGeometry(...p.size);
      case 'prism': {
        const [w, h, d] = p.size;
        const shape = new THREE.Shape([new THREE.Vector2(-w / 2, -h / 2), new THREE.Vector2(w / 2, -h / 2), new THREE.Vector2(0, h / 2)]);
        return new THREE.ExtrudeGeometry(shape, { depth: d, bevelEnabled: false }).translate(0, 0, -d / 2);
      }
      case 'sphere': {
        const r = p.r ?? 0.5;
        const h = p.h ?? r * 2;
        return p.half
          ? new THREE.SphereGeometry(r, p.segments ?? 32, p.rings ?? 12, 0, Math.PI * 2, 0, Math.PI / 2).scale(1, h / r, 1)
          : new THREE.SphereGeometry(r, p.segments ?? 24, p.rings ?? 12).scale(1, h / 2 / r, 1);
      }
      case 'cylinder': return new THREE.CylinderGeometry(p.top ?? 0.5, p.bottom ?? 0.5, p.h ?? 1, p.segments ?? 32);
      case 'cone': return new THREE.CylinderGeometry(0, p.bottom ?? 0.5, p.h ?? 1, p.segments ?? 32);
      case 'torus': {
        const inner = p.inner ?? 0.4;
        const outer = p.outer ?? 0.5;
        return new THREE.TorusGeometry((inner + outer) / 2, (outer - inner) / 2, p.segments ?? 16, p.rings ?? 48).rotateX(Math.PI / 2);
      }
      case 'capsule': return new THREE.CapsuleGeometry(p.r ?? 0.2, Math.max((p.h ?? 0.8) - 2 * (p.r ?? 0.2), 0), 8, 16);
      case 'loft': return loftGeometry(THREE, p);
      case 'tube': return tubeGeometry(THREE, p.points.map((q) => new THREE.Vector3(...q)), p.r ?? 0.1, p.r_end ?? p.r ?? 0.1);
      case 'extrude': return p.outline?.length > 2 ? extrudeGeometry(THREE, p.outline, p.depth ?? 0.1, p.bevel ?? 0) : null;
      default: return null;
    }
  };
  const animated = [];
  const add = (parent, p) => {
    let o;
    if (p.shape === 'group') {
      o = new THREE.Group();
      (p.parts || []).forEach((c) => add(o, c));
    } else {
      const g = geo(p);
      if (!g) return;
      o = new THREE.Mesh(g, mat(p));
    }
    place(o, p);
    if (p.anim) {
      o.userData.anim = { ...p.anim, y: o.position.y, rot: o.rotation.clone() };
      animated.push(o);
    }
    parent.add(o);
  };
  const root = new THREE.Group();
  place(root, def);
  const visual = def.render?.revision === 1 && Array.isArray(def.render.parts) && def.render.parts.length ? def.render.parts : (def.parts || []);
  visual.forEach((p) => add(root, p));
  // Same loops as the app: bob up and down, sway around an axis, spin.
  root.userData.animate = (t) => animated.forEach((o) => {
    const a = o.userData.anim;
    const k = (t % a.period) / a.period;
    if (a.type === 'bob') o.position.y = a.y + a.amp * (0.5 - 0.5 * Math.cos(k * Math.PI * 2));
    else if (a.type === 'sway') o.rotation[a.axis || 'y'] = a.rot[a.axis || 'y'] + Math.sin(k * Math.PI * 2) * (a.deg || 10) * D;
    else if (a.type === 'spin') o.rotation.y = a.rot.y + k * Math.PI * 2;
  });
  return root;
}

function loftGeometry(THREE, p) {
  const rings = p.rings;
  if (!Array.isArray(rings) || rings.length < 2 || rings.length > 32) return null;
  if (rings.some((r, i) => !Array.isArray(r) || r.length < 3 || r.length > 5
    || r.some(n => !Number.isFinite(n) || Math.abs(n) > 16)
    || r[1] <= 0.0001 || r[2] <= 0.0001 || (i > 0 && r[0] <= rings[i-1][0] + 0.0001))) return null;
  const sides = Math.max(8, Math.min(32, Math.trunc(Number(p.segments) || 20)));
  const positions = [], normals = [], order = [];
  const point = (r, x, z) => [(r[3] || 0) + r[1] * x, r[0], (r[4] || 0) + r[2] * z];
  for (let i = 0; i < rings.length; i++) {
    for (let j = 0; j < sides; j++) {
      const t = 2 * Math.PI * j / sides;
      const x = Math.cos(t), z = Math.sin(t);
      const here = point(rings[i], x, z);
      const prev = point(rings[Math.max(0, i - 1)], x, z);
      const next = point(rings[Math.min(rings.length - 1, i + 1)], x, z);
      const up = new THREE.Vector3(next[0] - prev[0], next[1] - prev[1], next[2] - prev[2]);
      const n = up.cross(new THREE.Vector3(-rings[i][1] * z, 0, rings[i][2] * x)).normalize();
      positions.push(...here);
      normals.push(n.x, n.y, n.z);
    }
  }
  for (let i = 0; i < rings.length - 1; i++) {
    for (let j = 0; j < sides; j++) {
      const k = (j + 1) % sides;
      const a = i * sides + j, b = i * sides + k, c = (i + 1) * sides + k, d = (i + 1) * sides + j;
      order.push(a, d, b, b, d, c);
    }
  }
  if (p.caps !== false) {
    for (const end of [0, rings.length - 1]) {
      const hub = positions.length / 3;
      positions.push(rings[end][3] || 0, rings[end][0], rings[end][4] || 0);
      normals.push(0, end === 0 ? -1 : 1, 0);
      for (let j = 0; j < sides; j++) {
        const i = 3 * (end * sides + j);
        positions.push(positions[i], positions[i + 1], positions[i + 2]);
        normals.push(0, end === 0 ? -1 : 1, 0);
        const a = hub + 1 + j, b = hub + 1 + (j + 1) % sides;
        if (end === 0) order.push(hub, a, b);
        else order.push(hub, b, a);
      }
    }
  }
  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3));
  geo.setAttribute('normal', new THREE.Float32BufferAttribute(normals, 3));
  geo.setIndex(order);
  return geo;
}

// A flat outline pushed out along z with a rounded edge; same algorithm as the app's.
function extrudeGeometry(THREE, outline, depth, bevel) {
  let pts = [];
  for (const [x, y] of outline) if (!pts.length || Math.hypot(x - pts[pts.length - 1][0], y - pts[pts.length - 1][1]) > 0.0005) pts.push([x, y]);
  if (pts.length > 3 && Math.hypot(pts[0][0] - pts[pts.length - 1][0], pts[0][1] - pts[pts.length - 1][1]) <= 0.0005) pts.pop();
  let area = 0;
  pts.forEach((a, i) => { const b = pts[(i + 1) % pts.length]; area += a[0] * b[1] - b[0] * a[1]; });
  if (area < 0) pts = pts.reverse();
  const n = pts.length;
  const norm = (v) => { const l = Math.hypot(v[0], v[1]) || 1; return [v[0] / l, v[1] / l]; };
  const normals = pts.map((cur, i) => {
    const prev = pts[(i - 1 + n) % n];
    const next = pts[(i + 1) % n];
    const e1 = norm([cur[0] - prev[0], cur[1] - prev[1]]);
    const e2 = norm([next[0] - cur[0], next[1] - cur[1]]);
    const n1 = [e1[1], -e1[0]];
    const n2 = [e2[1], -e2[0]];
    let m = [n1[0] + n2[0], n1[1] + n2[1]];
    m = Math.hypot(m[0], m[1]) ? norm(m) : n1;
    const k = Math.max(m[0] * n1[0] + m[1] * n1[1], 0.5);
    return [m[0] / k, m[1] / k];
  });
  bevel = Math.min(Math.max(bevel, 0), depth / 2);
  const half = depth / 2 - bevel;
  const steps = bevel > 0 ? 3 : 0;
  const rings = [];
  for (let k = -steps; k <= 0; k++) { const a = (Math.PI / 2) * k / Math.max(steps, 1); rings.push([bevel * (1 - Math.cos(a)), -half + bevel * Math.sin(a), a]); }
  for (let k = 0; k <= steps; k++) { const a = (Math.PI / 2) * k / Math.max(steps, 1); rings.push([bevel * (1 - Math.cos(a)), half + bevel * Math.sin(a), a]); }
  const pos = [];
  const nor = [];
  const vert = (i, r) => {
    const nn = norm(normals[i]);
    const c = Math.cos(r[2]);
    const v = [nn[0] * c, nn[1] * c, Math.sin(r[2])];
    const l = Math.hypot(...v) || 1;
    return [[pts[i][0] - normals[i][0] * r[0], pts[i][1] - normals[i][1] * r[0], r[1]], v.map((q) => q / l)];
  };
  const tri = (a, b, c) => { for (const v of [a, b, c]) { pos.push(...v[0]); nor.push(...v[1]); } };
  for (let r = 0; r < rings.length - 1; r++) {
    for (let i = 0; i < n; i++) {
      const j = (i + 1) % n;
      const A = vert(i, rings[r]); const B = vert(j, rings[r]); const C = vert(j, rings[r + 1]); const D = vert(i, rings[r + 1]);
      tri(A, B, C);
      tri(A, C, D);
    }
  }
  const cap = pts.map((p, i) => new THREE.Vector2(p[0] - normals[i][0] * bevel, p[1] - normals[i][1] * bevel));
  const top = depth / 2;
  for (let [a, b, c] of THREE.ShapeUtils.triangulateShape(cap, [])) {
    const A = cap[a]; let B = cap[b]; let C = cap[c];
    if ((B.x - A.x) * (C.y - A.y) - (B.y - A.y) * (C.x - A.x) < 0) [B, C] = [C, B];
    tri([[A.x, A.y, top], [0, 0, 1]], [[B.x, B.y, top], [0, 0, 1]], [[C.x, C.y, top], [0, 0, 1]]);
    tri([[A.x, A.y, -top], [0, 0, -1]], [[C.x, C.y, -top], [0, 0, -1]], [[B.x, B.y, -top], [0, 0, -1]]);
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('normal', new THREE.Float32BufferAttribute(nor, 3));
  return g;
}

// Tapering tube along a Catmull-Rom curve with a rounded tip (tails and the like).
function tubeGeometry(THREE, points, r0, r1) {
  const curve = new THREE.CatmullRomCurve3(points, false, 'catmullrom', 0.5);
  const steps = (points.length - 1) * 8;
  const frames = curve.computeFrenetFrames(steps, false);
  const sides = 12;
  const pos = [];
  const rings = [];
  for (let i = 0; i <= steps; i++) rings.push({ c: curve.getPointAt(i / steps), r: r0 + (r1 - r0) * (i / steps), n: frames.normals[i], b: frames.binormals[i] });
  const end = rings[rings.length - 1];
  const dir = curve.getTangentAt(1);
  for (let k = 1; k <= 4; k++) {
    const a = (Math.PI / 2) * (k / 4);
    rings.push({ c: end.c.clone().addScaledVector(dir, r1 * Math.sin(a)), r: r1 * Math.cos(a), n: end.n, b: end.b });
  }
  const ring = (R) => Array.from({ length: sides + 1 }, (_, s) => {
    const ang = (Math.PI * 2 * s) / sides;
    return R.c.clone().addScaledVector(R.n, Math.cos(ang) * R.r).addScaledVector(R.b, Math.sin(ang) * R.r);
  });
  const all = rings.map(ring);
  for (let i = 0; i < all.length - 1; i++) {
    for (let s = 0; s < sides; s++) {
      // Counter-clockwise seen from outside (three.js front faces), so the tube isn't inside out.
      for (const v of [all[i][s], all[i][s + 1], all[i + 1][s], all[i][s + 1], all[i + 1][s + 1], all[i + 1][s]]) pos.push(v.x, v.y, v.z);
    }
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.computeVertexNormals();
  return g;
}

// What someone wears: `accessories` from the API, else the old single hat.
const wornOf = (u) => (Array.isArray(u.accessories) ? u.accessories : u.hat && u.hat !== 'none' ? [u.hat] : []);

// Clothing pictures, worn bottom to top. The body shader in the game (melly_body.gdshader)
// finds every point of a shirt from where that point of the body is in the rest pose; the
// same arithmetic lives below, so a shirt looks here exactly like it does in the app.
const CLOTH_MAX = 5;
async function clothTextures(THREE, u) {
  const ids = Array.isArray(u.clothes) ? u.clothes.slice(0, CLOTH_MAX) : [];
  if (!ids.length) return [];
  const loader = new THREE.TextureLoader();
  const out = await Promise.all(ids.map(async (id) => {
    try {
      const tex = await loader.loadAsync(`/api/clothing/${encodeURIComponent(id)}/image`);
      tex.flipY = false;
      tex.colorSpace = THREE.SRGBColorSpace;
      // No mips: across a fold of the template the UV jumps, and a mip would smear the seam.
      tex.generateMipmaps = false;
      tex.minFilter = THREE.LinearFilter;
      return tex;
    } catch { return null; }
  }));
  return out.filter(Boolean);
}

const CLOTH_GLSL = `
uniform int clothCount;
uniform sampler2D cloth0;
uniform sampler2D cloth1;
uniform sampler2D cloth2;
uniform sampler2D cloth3;
uniform sampler2D cloth4;
varying vec3 vRest;
varying float vPart;

void partBox(int p, out vec3 mn, out vec3 sz, out vec2 o) {
  if (p == 0) { mn = vec3(-0.83, 2.0, -0.39); sz = vec3(1.66, 2.0, 0.78); o = vec2(16.0, 16.0); }
  else if (p == 2) { mn = vec3(0.79118, 1.88, -0.37986); sz = vec3(0.83764, 2.0, 0.75972); o = vec2(16.0, 382.0); }
  else if (p == 3) { mn = vec3(-1.62882, 1.88, -0.37986); sz = vec3(0.83764, 2.0, 0.75972); o = vec2(512.0, 16.0); }
  else if (p == 4) { mn = vec3(0.03004, 0.0, -0.42723); sz = vec3(0.79992, 2.0, 0.85446); o = vec2(688.0, 382.0); }
  else { mn = vec3(-0.82996, 0.0, -0.42723); sz = vec3(0.79992, 2.0, 0.85446); o = vec2(346.0, 382.0); }
}

vec2 clothUv(int p, vec3 pos) {
  vec3 mn, sz; vec2 o;
  partBox(p, mn, sz, o);
  vec3 d = (pos - (mn + sz * 0.5)) / (sz * 0.5);
  vec3 f = clamp((pos - mn) / sz, 0.003, 0.997);
  float fw = floor(sz.x * 96.0 + 0.5);
  float fh = floor(sz.y * 96.0 + 0.5);
  float fd = floor(sz.z * 96.0 + 0.5);
  vec3 a = abs(d);
  vec2 px;
  if (a.z >= a.x && a.z >= a.y) {
    px = d.z > 0.0
      ? o + vec2(fd, fd) + vec2(f.x * fw, (1.0 - f.y) * fh)
      : o + vec2(2.0 * fd + fw, fd) + vec2((1.0 - f.x) * fw, (1.0 - f.y) * fh);
  } else if (a.x >= a.y) {
    px = d.x < 0.0
      ? o + vec2(0.0, fd) + vec2(f.z * fd, (1.0 - f.y) * fh)
      : o + vec2(fd + fw, fd) + vec2((1.0 - f.z) * fd, (1.0 - f.y) * fh);
  } else {
    px = d.y > 0.0
      ? o + vec2(fd, 0.0) + vec2(f.x * fw, f.z * fd)
      : o + vec2(fd, fd + fh) + vec2(f.x * fw, (1.0 - f.z) * fd);
  }
  return px / vec2(1024.0, 768.0);
}

vec3 clothOver(vec3 under, vec4 c) { return mix(under, c.rgb, c.a); }

vec3 dressed(vec3 under) {
  int p = int(vPart + 0.5);
  if (p == 1 || clothCount == 0) return under;
  vec2 uv = clothUv(p, vRest);
  vec3 col = under;
  col = clothOver(col, texture2D(cloth0, uv));
  if (clothCount > 1) col = clothOver(col, texture2D(cloth1, uv));
  if (clothCount > 2) col = clothOver(col, texture2D(cloth2, uv));
  if (clothCount > 3) col = clothOver(col, texture2D(cloth3, uv));
  if (clothCount > 4) col = clothOver(col, texture2D(cloth4, uv));
  return col;
}
`;

let blankTex = null;
function dressMaterials(THREE, materials, textures) {
  if (!blankTex) {
    blankTex = new THREE.DataTexture(new Uint8Array([0, 0, 0, 0]), 1, 1);
    blankTex.needsUpdate = true;
  }
  for (const mat of materials) {
    mat.onBeforeCompile = (shader) => {
      shader.uniforms.clothCount = { value: textures.length };
      for (let i = 0; i < CLOTH_MAX; i++) shader.uniforms['cloth' + i] = { value: textures[i] || blankTex };
      shader.vertexShader = `attribute float aPart;\nvarying vec3 vRest;\nvarying float vPart;\n${shader.vertexShader}`
        .replace('#include <begin_vertex>', '#include <begin_vertex>\n  vRest = position;\n  vPart = aPart;');
      shader.fragmentShader = CLOTH_GLSL + shader.fragmentShader
        .replace('#include <color_fragment>', '#include <color_fragment>\n  diffuseColor.rgb = dressed(diffuseColor.rgb);');
    };
    mat.customProgramCacheKey = () => 'cloth' + textures.length;
    mat.needsUpdate = true;
  }
}

async function buildMelly(u) {
  const { THREE, GLTFLoader } = await loadThree();
  const gltf = await new GLTFLoader().loadAsync('/models/melly.glb');
  const model = gltf.scene;
  const colors = { ...DEFAULT_COLORS, ...(u.colors || {}) };
  const tints = BODY_PARTS.map((p) => new THREE.Color(colors[p]));
  const faceTex = await new THREE.TextureLoader().loadAsync(`/img/faces/${FACE_SLUGS[u.face] || 'grin'}.png`);
  faceTex.flipY = false;
  faceTex.colorSpace = THREE.SRGBColorSpace;
  const clothes = await clothTextures(THREE, u);
  const bodies = [];
  const bones = {};
  model.traverse((o) => {
    if (o.isBone) bones[o.name] = o;
    if (!o.isMesh) return;
    if (o.material.name === 'Face') {
      o.material = new THREE.MeshLambertMaterial({ map: faceTex, transparent: true, alphaTest: 0.4 });
      return;
    }
    // Each vertex takes the color of the bone that moves it most (same as the game's shader).
    const g = o.geometry;
    const idx = g.attributes.skinIndex;
    const wt = g.attributes.skinWeight;
    const base = g.attributes.color;
    const out = new Float32Array(idx.count * 3);
    const parts = new Float32Array(idx.count);
    for (let i = 0; i < idx.count; i++) {
      let best = 0;
      for (let k = 1; k < 4; k++) if (wt.getComponent(i, k) > wt.getComponent(i, best)) best = k;
      const part = idx.getComponent(i, best);
      const c = tints[part] || tints[0];
      const shade = base ? base.getX(i) : 1;
      out[i * 3] = c.r * shade; out[i * 3 + 1] = c.g * shade; out[i * 3 + 2] = c.b * shade;
      parts[i] = part;
    }
    g.setAttribute('color', new THREE.BufferAttribute(out, 3));
    g.setAttribute('aPart', new THREE.BufferAttribute(parts, 1));
    o.material = new THREE.MeshLambertMaterial({ vertexColors: true });
    bodies.push(o.material);
  });
  if (clothes.length) dressMaterials(THREE, bodies, clothes);
  const catalog = await loadAccessories();
  const worn = [];
  for (const id of wornOf(u)) {
    const def = catalog.items?.find((it) => it.id === id);
    const bone = def && bones[def.bone || 'Head'];
    if (!bone) continue;
    const acc = buildAccessory(THREE, def);
    bone.add(acc);
    worn.push(acc);
  }
  // Halos bob, tails sway, like in the game.
  const animateHat = (t) => worn.forEach((acc) => acc.userData.animate(t));
  return { THREE, gltf, model, animateHat };
}

// Spinning, waving Melly in the player's look. The bust stays as a fallback
// until WebGL and the model are ready, or for good if either fails.
async function mellyViewer(el, u) {
  try {
    const { THREE, gltf, model, animateHat } = await buildMelly(u);
    if (!el.isConnected) return;
    const w = el.clientWidth || 240;
    const h = el.clientHeight || 300;
    const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.setSize(w, h);
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    const scene = new THREE.Scene();
    scene.add(new THREE.HemisphereLight(0xffffff, 0x5b4a80, 2.2));
    const sun = new THREE.DirectionalLight(0xffffff, 1.6);
    sun.position.set(2, 4, 5);
    scene.add(sun);

    const pivot = new THREE.Group();
    pivot.add(model);
    scene.add(pivot);
    const box = new THREE.Box3().setFromObject(model);
    const size = box.getSize(new THREE.Vector3());
    model.position.y = -box.min.y - size.y / 2;
    const camera = new THREE.PerspectiveCamera(28, w / h, 0.1, 100);
    camera.position.set(0, size.y * 0.04, size.y * 3.1);
    camera.lookAt(0, 0, 0);

    const mixer = new THREE.AnimationMixer(model);
    const clip = (name) => THREE.AnimationClip.findByName(gltf.animations, name);
    const idle = clip('Idle') && mixer.clipAction(clip('Idle')).play();
    const wave = () => {
      if (!clip('Wave')) return;
      const a = mixer.clipAction(clip('Wave'));
      a.reset().setLoop(THREE.LoopOnce, 1).fadeIn(0.15).play();
      idle?.fadeOut(0.15);
      setTimeout(() => { a.fadeOut(0.3); idle?.reset().fadeIn(0.3).play(); }, (clip('Wave').duration - 0.3) * 1000);
    };

    el.innerHTML = '';
    el.appendChild(renderer.domElement);
    el.classList.add('live');
    let yaw = 0.35, spin = 0.25, dragging = false, lastX = 0, moved = 0;
    const cv = renderer.domElement;
    cv.addEventListener('pointerdown', (e) => { dragging = true; lastX = e.clientX; moved = 0; cv.setPointerCapture(e.pointerId); });
    cv.addEventListener('pointermove', (e) => {
      if (!dragging) return;
      const dx = e.clientX - lastX;
      lastX = e.clientX; moved += Math.abs(dx);
      yaw += dx * 0.012; spin = dx * 0.6;
    });
    cv.addEventListener('pointerup', () => { dragging = false; if (moved < 6) wave(); });
    const start = performance.now();
    let last = start;
    setTimeout(wave, 500);
    const frame = () => {
      if (!el.isConnected) { renderer.dispose(); return; }
      const now = performance.now();
      const dt = Math.min((now - last) / 1000, 0.05);
      last = now;
      if (!dragging) { spin += (0.25 - spin) * Math.min(1, dt * 1.5); yaw += spin * dt; }
      pivot.rotation.y = yaw;
      mixer.update(dt);
      animateHat((now - start) / 1000);
      renderer.render(scene, camera);
      requestAnimationFrame(frame);
    };
    frame();
  } catch (e) {
    console.warn('3D preview unavailable', e);
  }
}

// Renders the head-and-shoulders portrait the same way the app does (client/scripts/autoload/busts.gd)
// and uploads it, so a look changed on the website shows up on every picture right away.
// The hash is web-only on purpose: the app re-renders its own version the next time it opens.
async function uploadMyBust() {
  const { THREE, gltf, model } = await buildMelly(state.me);
  const SIZE = 256;
  const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true, preserveDrawingBuffer: true });
  renderer.setSize(SIZE, SIZE);
  renderer.setPixelRatio(1);
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.toneMapping = THREE.AgXToneMapping;
  const scene = new THREE.Scene();
  scene.add(new THREE.AmbientLight(0xe6e0ff, 1.6));
  const key = new THREE.DirectionalLight(0xffffff, 3.2);
  key.position.set(1.2, 2.2, 3);
  scene.add(key);
  const fill = new THREE.DirectionalLight(0xb89cff, 1.0);
  fill.position.set(-2.5, 0.8, -2);
  scene.add(fill);
  model.scale.setScalar(0.34);
  model.rotation.y = 0.25;
  scene.add(model);
  const mixer = new THREE.AnimationMixer(model);
  const idle = THREE.AnimationClip.findByName(gltf.animations, 'Idle');
  if (idle) mixer.clipAction(idle).play();
  mixer.update(0);
  const camera = new THREE.PerspectiveCamera(24, 1, 0.05, 50);
  camera.position.set(0.25, 1.66, 2.1);
  camera.lookAt(0, 1.48, 0);
  renderer.render(scene, camera);
  const png = renderer.domElement.toDataURL('image/png').split(',')[1];
  renderer.dispose();
  const r = await api('POST', '/api/me/render', { hash: 'web' + Date.now().toString(36), png });
  state.me.render = r.render;
}

// Playing first, then online, then everyone else.
function sortFriends(list) {
  const rank = (f) => (f.playing ? 2 : f.online ? 1 : 0);
  return [...list].sort((a, b) => rank(b) - rank(a) || a.display_name.localeCompare(b.display_name));
}

// Round avatar with a status ring; tapping a friend who is playing joins their server.
function friendChip(f) {
  const ring = f.playing ? 'play' : f.online ? 'on' : '';
  const inner = `<span class="ring ${ring}">${bust(f)}</span><b>${nickHtml(f)}</b>`;
  return f.playing
    ? `<button class="chip" data-play="${esc(f.playing.server_id)}" data-game="${esc(f.playing.game)}">${inner}<small>${t('join')}</small></button>`
    : `<a class="chip" href="/u/${encodeURIComponent(f.username)}" data-link>${inner}</a>`;
}

// --- communities ---------------------------------------------------------------------

const roleName = (n) => (['Owner', 'Admin', 'Builder', 'Member'].includes(n) ? t('role_' + n) : n);
const emblem = (c, px = 48) => `<span class="emblem" style="width:${px}px;height:${px}px;font-size:${Math.round(px * 0.5)}px;background:${esc(c.color || '#b79cff')}">${esc(String(c.name || '?').slice(0, 1).toUpperCase())}</span>`;
const communityRow = (c) => `<a class="card row cm-row" href="/c/${c.id}" data-link>${emblem(c)}<div class="grow"><h3 style="margin:0">${esc(c.name)}</h3>
  <span class="muted">${esc(t('cm_members', c.members))}${c.role_name ? ' · ' + esc(roleName(c.role_name)) : ''}</span></div></a>`;

async function communitiesPage(root) {
  if (!state.me) { sessionStorage.setItem('after_login', location.pathname); return go('/login'); }
  root.innerHTML = `<div class="row" style="justify-content:space-between;flex-wrap:wrap"><div><h1 style="margin-bottom:4px">${t('communities')}</h1>
      <p class="muted" style="margin-top:0">${t('cm_sub')}</p></div><button class="btn" id="cmnew">${t('cm_create')}</button></div>
    <input id="cmq" placeholder="${esc(t('cm_search'))}" style="margin:8px 0 16px">
    <div class="stack" id="cml"><div class="loader"><i></i></div></div>`;
  const load = async () => {
    const q = $('#cmq').value.trim();
    const [mine, found] = await Promise.all([q ? { communities: [] } : api('GET', '/api/communities/mine'), api('GET', '/api/communities?q=' + encodeURIComponent(q))]);
    const mineIds = new Set(mine.communities.map((c) => c.id));
    const rest = found.communities.filter((c) => !mineIds.has(c.id));
    $('#cml').innerHTML = (mine.communities.length ? `<h2>${t('cm_mine')}</h2>${mine.communities.map(communityRow).join('')}` : '')
      + `<h2>${t(q ? 'cm_found' : 'cm_popular')}</h2>` + (rest.length ? rest.map(communityRow).join('') : `<div class="empty">${t('cm_none')}</div>`);
  };
  let timer = 0;
  $('#cmq').addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(load, 300); });
  $('#cmnew').addEventListener('click', () => {
    const bg = modal(`<h3>${t('cm_create')}</h3><form class="stack" id="cmf"><input name="name" maxlength="40" required placeholder="${esc(t('cm_name'))}">
      <textarea name="description" maxlength="1000" rows="3" placeholder="${esc(t('cm_desc'))}"></textarea>
      <p class="muted" style="margin:0">${t('cm_price')}</p><div class="error"></div>
      <div class="row" style="flex-wrap:wrap"><button class="btn" value="pieces">${t('cm_create_for', '10 ' + PIECE_SVG(18))}</button><button class="btn ghost" value="orbs">${t('cm_create_for', '100 ' + ORB_SVG(18))}</button></div></form>`);
    $('#cmf', bg).addEventListener('submit', async (e) => {
      e.preventDefault();
      const f = new FormData(e.target);
      try {
        const r = await api('POST', '/api/communities', { name: f.get('name'), description: f.get('description'), currency: e.submitter?.value || 'pieces' });
        bg.remove();
        toast(t('cm_created'));
        go('/c/' + r.community.id);
      } catch (err) { $('.error', bg).textContent = err.message; }
    });
  });
  await load();
}

async function communityPage(root, id) {
  if (!state.me) { sessionStorage.setItem('after_login', location.pathname); return go('/login'); }
  const { community: c } = await api('GET', `/api/communities/${id}`);
  const me = c.me;
  const perms = new Set(me?.perms || []);
  let tab = 'channels';
  let channel = c.channels[0]?.id;
  let last = 0;
  root.innerHTML = `<div class="card row cm-head" style="flex-wrap:wrap">${emblem(c, 72)}<div class="grow"><h1 style="margin:0">${esc(c.name)}</h1>
      <span class="muted">${esc(t('cm_members', c.members))}${c.owner ? ' · ' + t('cm_by', nickHtml(c.owner)) : ''}</span></div>
      ${me ? (me.rank < 255 ? `<button class="btn ghost" id="cmleave">${t('cm_leave')}</button>` : '') : c.banned ? `<b class="danger">${t('cm_banned')}</b>` : `<button class="btn mint" id="cmjoin">${t('cm_join')}</button>`}</div>
    ${c.description ? `<p class="muted">${esc(c.description)}</p>` : ''}
    <div class="tabs" id="cmtabs"><button class="on" data-t="channels">${t('cm_channels')}</button><button data-t="members">${t('cm_people')}</button><button data-t="places">${t('cm_places')}</button>${me ? `<button data-t="bank">${t('cm_bank')}</button>` : ''}</div>
    <div id="cmbody"></div>${perms.has('manage') ? `<p class="muted">${t('cm_manage_app')}</p>` : ''}`;
  $('#cmjoin')?.addEventListener('click', async () => { try { await api('POST', `/api/communities/${id}/join`); render(); } catch (e) { toast(e.message, 'error'); } });
  $('#cmleave')?.addEventListener('click', async () => { if (confirm(t('cm_leave_q'))) { await api('POST', `/api/communities/${id}/leave`); render(); } });
  const msgHtml = (m) => `<div class="cm-msg" data-mid="${m.id}"><a href="/u/${encodeURIComponent(m.author.username)}" data-link>${bust(m.author, 'small')}</a>
    <div class="grow"><div><b>${nameHtml(m.author)}</b> <span class="muted" style="font-size:13px">${esc(ago(m.created_at))}</span></div><div class="cm-body">${esc(m.body)}</div></div></div>`;
  const poll = async () => {
    if (tab !== 'channels' || !$('#cmmsgs')) return;
    const box = $('#cmmsgs');
    const atBottom = box.scrollTop + box.clientHeight >= box.scrollHeight - 40;
    const { messages } = await api('GET', `/api/communities/${id}/channels/${channel}/messages?after=${last}`);
    if (!messages.length) return;
    $('#cmempty')?.remove();
    box.insertAdjacentHTML('beforeend', messages.map(msgHtml).join(''));
    last = messages[messages.length - 1].id;
    if (atBottom) box.scrollTop = box.scrollHeight;
  };
  const timer = setInterval(poll, 3000);
  cleanups.push(() => clearInterval(timer));
  const draw = async () => {
    root.querySelectorAll('#cmtabs button').forEach((b) => b.classList.toggle('on', b.dataset.t === tab));
    const body = $('#cmbody');
    if (tab === 'channels') {
      const ch = c.channels.find((x) => x.id === channel) || c.channels[0];
      const canWrite = me && perms.has('post') && me.rank >= ch.post_rank;
      body.innerHTML = `<div class="row" style="flex-wrap:wrap;gap:8px;margin:12px 0 10px">${c.channels.map((x) => `<button class="pill ${x.id === ch.id ? 'on' : ''}" data-ch="${x.id}"># ${esc(x.name)}</button>`).join('')}</div>
        <div class="card cm-msgs" id="cmmsgs"><div class="loader"><i></i></div></div>
        ${canWrite ? `<form class="row" id="cmsend" style="margin-top:10px"><input name="text" maxlength="1000" autocomplete="off" placeholder="${esc(t('cm_write', ch.name))}" class="grow"><button class="btn">${t('send')}</button></form>`
          : `<p class="muted">${t(me ? 'cm_cant_write' : 'cm_join_to_write')}</p>`}`;
      body.querySelectorAll('[data-ch]').forEach((b) => b.addEventListener('click', () => { channel = Number(b.dataset.ch); draw(); }));
      const { messages } = await api('GET', `/api/communities/${id}/channels/${ch.id}/messages`);
      const box = $('#cmmsgs');
      box.innerHTML = messages.length ? messages.map(msgHtml).join('') : `<div class="empty" id="cmempty">${t('cm_no_messages')}</div>`;
      last = messages.length ? messages[messages.length - 1].id : 0;
      box.scrollTop = box.scrollHeight;
      $('#cmsend')?.addEventListener('submit', async (e) => {
        e.preventDefault();
        const input = e.target.text;
        const text = input.value.trim();
        if (!text) return;
        input.value = '';
        try { await api('POST', `/api/communities/${id}/channels/${ch.id}/messages`, { text }); box.scrollTop = box.scrollHeight; await poll(); }
        catch (err) { toast(err.message, 'error'); input.value = text; }
      });
    } else if (tab === 'members') {
      body.innerHTML = '<div class="loader"><i></i></div>';
      const { members } = await api('GET', `/api/communities/${id}/members`);
      const roles = Object.fromEntries(c.roles.map((r) => [r.id, r]));
      body.innerHTML = `<div class="stack">${members.map((m) => `<a class="card row" href="/u/${encodeURIComponent(m.username)}" data-link>${bust(m, 'small')}
        <div class="grow"><b>${nameHtml(m)}</b><div class="muted">@${esc(m.username)}</div></div><b class="${(roles[m.role_id]?.rank || 0) >= 200 ? 'accent' : 'muted'}">${esc(roleName(roles[m.role_id]?.name || ''))}</b></a>`).join('')}</div>`;
    } else if (tab === 'bank') {
      // The balance and history; the owner (or a role with "bank") pays members, one or several at once.
      body.innerHTML = '<div class="loader"><i></i></div>';
      const bank = await api('GET', `/api/communities/${id}/bank`);
      const members = bank.can_pay && bank.bank > 0 ? (await api('GET', `/api/communities/${id}/members`)).members : [];
      body.innerHTML = `<div class="card row" style="margin-top:12px">${PIECE_SVG(36)}<div class="grow"><b style="font-size:30px">${bank.bank}</b><div class="muted">${esc(t('cm_bank_about'))}</div></div></div>
        ${members.length ? `<form class="stack" id="cmpay" style="margin-top:12px">${members.map((m) => `<div class="card row">${bust(m, 'small')}<div class="grow"><b>${nameHtml(m)}</b></div>
          <input type="number" min="0" max="${bank.bank}" step="1" value="0" name="u${m.id}" data-uid="${m.id}" style="width:110px"></div>`).join('')}
          <button class="btn" style="align-self:flex-start">${t('cm_bank_pay')}</button></form>` : ''}
        <h3>${t('cm_bank_history')}</h3>
        ${bank.log.length ? `<div class="stack">${bank.log.map((e) => `<div class="card row"><span class="grow">${esc(e.reason === 'gamepass_sale' ? t('cm_bank_sale') : ['visit_reward', 'visit_rewards'].includes(e.reason) ? t('visit_rewards') : t('cm_bank_to', e.user?.display_name || '?'))}</span>
          <b class="${e.delta > 0 ? 'mint' : 'danger'}">${e.delta > 0 ? '+' : ''}${e.delta}</b></div>`).join('')}</div>` : `<div class="empty">${t('cm_bank_empty')}</div>`}`;
      $('#cmpay')?.addEventListener('submit', async (e) => {
        e.preventDefault();
        const payouts = [...e.target.querySelectorAll('[data-uid]')].map((i) => ({ user_id: Number(i.dataset.uid), amount: Math.floor(Number(i.value) || 0) })).filter((p) => p.amount > 0);
        if (!payouts.length) return;
        try {
          const r = await api('POST', `/api/communities/${id}/bank/pay`, { payouts });
          if (state.me && r.wallet) state.me.wallet = r.wallet;
          toast(t('cm_bank_paid'));
          renderNav(location.pathname);
          draw();
        } catch (err) { toast(err.message, 'error'); }
      });
    } else {
      body.innerHTML = '<div class="loader"><i></i></div>';
      const { places } = await api('GET', `/api/communities/${id}/places`);
      const earns = perms.has('bank') || me?.rank === 255 || c.owner?.id === state.me?.id;
      body.innerHTML = places.length ? `<div class="places">${places.map((p) => earns
        ? `<div class="community-reward-card">${placeCard(p)}<a class="subtle-link" href="/place/${encodeURIComponent(p.id)}#visit-rewards" data-link>${t('visit_rewards')} ${icon('arrow', 15)}</a></div>`
        : placeCard(p)).join('')}</div>` : `<div class="empty">${t('cm_no_places')}</div>`;
    }
  };
  root.querySelectorAll('#cmtabs button').forEach((b) => b.addEventListener('click', () => { tab = b.dataset.t; draw(); }));
  await draw();
}

function placeCard(p) {
  const total = p.likes + p.dislikes;
  const rating = total ? Math.round((100 * p.likes) / total) + '%' : '–';
  return `<a class="card place-card" href="/place/${encodeURIComponent(p.id)}" data-link>
    <img src="${esc(p.cover || '/img/place-cover.png')}" width="800" height="450" alt="" loading="lazy" decoding="async">
    <div class="place-card-body"><h3>${esc(field(p, 'name'))}</h3>
      <div class="muted place-card-maker">${t('by')} ${p.community ? esc(p.community.name) : nameHtml(p.author)}</div>
      <div class="place-card-facts"><span aria-label="${esc(total ? t('liked', rating) : t('no_ratings'))}">♥ ${rating}</span>
        <span><i class="dot ${p.playing > 0 ? 'on' : ''}"></i> ${esc(t('playing_n', p.playing))}</span></div>
      ${p.played_at ? `<div class="place-card-date">${icon('history', 15)}${esc(t('last_played', ago(p.played_at)))}</div>` : ''}
    </div></a>`;
}

async function placePage(root, id) {
  if (!state.me) return loginForCurrentPage();
  root.dataset.view = 'place';
  let focusRewards = location.hash === '#visit-rewards';
  let request = 0;
  const draw = async (keepFocus = '') => {
    const current = ++request;
    const { place: p, servers } = await api('GET', '/api/places/' + encodeURIComponent(id));
    if (!root.isConnected || current !== request) return;
    const total = p.likes + p.dislikes;
    const pct = total ? Math.round((100 * p.likes) / total) : 0;
    const rating = total ? pct + '%' : '–';
    const created = new Date(p.created_at).toLocaleDateString(state.lang === 'ru' ? 'ru-RU' : 'en-US');
    const mine = p.author.id === state.me?.id;
    const studio = p.kind === 'studio';
    const game = `data-game="${esc(p.id)}"`;
    const creator = p.community
      ? `<a class="detail-creator" href="/c/${p.community.id}" data-link>${emblem(p.community, 30)}${t('by')} <b>${esc(p.community.name)}</b></a>`
      : `<a class="detail-creator" href="/u/${encodeURIComponent(p.author.username)}" data-link>${p.author.id ? bust(p.author, 'small') : ''}${t('by')} <b>${nameHtml(p.author)}</b></a>`;
    const serverRows = servers.map((s) => `<div class="card server">
      <div class="grow"><h3>${esc(field(s, 'name'))}</h3><span class="muted">${s.friends.length ? esc(t('friends_here', s.friends.join(', '))) : '#' + esc(s.id)}</span></div>
      <div class="server-load"><b>${s.players} / ${s.max_players}</b><div class="meter" aria-hidden="true"><i style="width:${(s.players / Math.max(1, s.max_players)) * 100}%"></i></div></div>
      <button class="btn mint" data-play="${esc(s.id)}" ${game} ${s.players >= s.max_players ? 'disabled' : ''}>${s.players >= s.max_players ? t('full') : t('join')}</button>
    </div>`).join('');
    root.innerHTML = `<a href="${esc(discoverBack)}" data-link class="subtle-link back-discover">${icon('back', 17)}${t('discover')}</a>
      <section class="detail-hero" aria-labelledby="place-title">
        <img class="detail-cover" src="${esc(p.cover || '/img/place-cover.png')}" width="800" height="450" alt="" fetchpriority="high">
        <div class="detail-info">
          <p class="eyebrow">${t(studio ? 'place_community' : 'place_official')}</p>
          <div class="detail-title">${p.cover_square ? `<img src="${esc(p.cover_square)}" width="56" height="56" alt="">` : ''}<h1 id="place-title">${esc(field(p, 'name'))}</h1></div>
          ${creator}
          <div class="detail-facts">
            ${p.visibility !== 'public' ? `<span class="pill">${esc(t('vis_' + p.visibility))}</span>` : ''}
            <span class="pill"><i class="dot ${p.playing > 0 ? 'on' : ''}"></i>${esc(t('playing_n', p.playing))}</span>
            <span class="pill">${esc(t('visits_n', p.visits))}</span><span class="pill">♥ ${esc(total ? t('liked', rating) : t('no_ratings'))}</span>
          </div>
          <div class="detail-actions">
            <button type="button" class="btn big" data-play="auto" ${game}>${icon('play', 20)}${t('play')}</button>
            ${bookmarkButton(p, true)}
          </div>
          <p class="muted detail-play-hint">${t('play_hint')}</p>
          <div class="detail-feedback">
            <button type="button" class="btn small ${p.my_vote === 1 ? '' : 'ghost'}" data-vote="like" aria-label="${t('like_place')}" aria-pressed="${p.my_vote === 1}">${THUMB} ${p.likes}</button>
            <button type="button" class="btn small ${p.my_vote === -1 ? '' : 'ghost'}" data-vote="dislike" aria-label="${t('dislike_place')}" aria-pressed="${p.my_vote === -1}">${THUMB_DOWN} ${p.dislikes}</button>
            <button type="button" class="btn small ghost" data-copy-place>${icon('link', 17)}${t('copy_link')}</button>
          </div>
        </div>
      </section>
      <section class="card detail-about"><h2>${t('about')}</h2><p>${esc(field(p, 'description')) || `<span class="muted">${t('no_description')}</span>`}</p>
        <div class="detail-about-foot"><span class="muted">${esc(t('created', created))}${studio && p.updated_at ? ' · ' + esc(t('updated', ago(p.updated_at))) : ''}</span>
          ${studio && !mine ? `<button class="link danger" id="report-place">${t('report_place')}</button>${isStaff() ? `<button class="btn small danger" id="staff-del-place">${t('delete')}</button>` : ''}` : ''}</div>
      </section>
      ${studio && (mine || p.community) ? '<section id="visit-rewards" class="detail-section plus-card reward-panel" tabindex="-1" hidden></section>' : ''}
      ${studio && mine ? '<div id="owner" class="detail-section"></div>' : ''}
      <section class="detail-section" aria-labelledby="server-title">
        <div class="catalog-heading"><div><h2 id="server-title">${t('place_live')}</h2><p class="muted">${esc(t('server_count', servers.length))}</p></div>
          <button type="button" class="btn ghost" data-play="new" ${game}>${t('new_server')}</button></div>
        <div class="stack">${serverRows || `<div class="empty">${t('no_servers')}</div>`}</div>
      </section>
      ${studio ? '<div id="passes" class="detail-section"></div><div id="badges" class="detail-section"></div>' : ''}
      <section id="comments" class="detail-section"></section>`;
    bindBookmark($('[data-bookmark]', root), p);
    $('[data-copy-place]', root).addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(new URL('/place/' + encodeURIComponent(p.id), location.origin).href);
        toast(t('copied'));
      } catch { toast(t('copy_link_error'), 'error'); }
    });
    let voting = false;
    root.querySelectorAll('[data-vote]').forEach((b) => b.addEventListener('click', async () => {
      if (voting) return;
      voting = true;
      const desired = b.dataset.vote === 'like' ? 1 : -1;
      b.setAttribute('aria-busy', 'true');
      try {
        await api('POST', `/api/places/${encodeURIComponent(id)}/vote`, { value: p.my_vote === desired ? 0 : desired });
        if (root.isConnected) await draw(`[data-vote="${b.dataset.vote}"]`);
      } catch (e) { if (root.isConnected) toast(e.message, 'error'); }
      finally { voting = false; b.removeAttribute('aria-busy'); }
    }));
    $('#report-place', root)?.addEventListener('click', () => reportDialog(p.author, { place_id: p.id }));
    $('#staff-del-place', root)?.addEventListener('click', async () => {
      if (!confirm(`${t('delete_place_q')}\n\n${field(p, 'name')} · @${p.author.username}`)) return;
      try {
        await api('DELETE', `/api/studio/places/${encodeURIComponent(p.id)}`);
        if (root.isConnected) { toast(t('saved')); go('/discover'); }
      } catch (e) { if (root.isConnected) toast(e.message, 'error'); }
    });
    const reward = $('#visit-rewards', root);
    if (reward) {
      visitRewardsBlock(reward, p, { mine, focus: focusRewards });
      focusRewards = false;
    }
    if (studio && mine) ownerPanel($('#owner', root), p, draw);
    if (studio) passesBlock($('#passes', root), p, mine).catch(() => {});
    if (studio) badgesBlock($('#badges', root), p, mine).catch(() => {});
    commentsBlock($('#comments', root), p);
    if (keepFocus) $(keepFocus, root)?.focus({ preventScroll: true });
  };
  await draw();
}

// Your own place: everything about it except the world itself (that's the app's Studio),
// and the numbers.
async function ownerPanel(box, p, redraw) {
  const vis = ['private', 'friends', 'public'];
  const ed = p.edit || { name: p.name, description: p.description, i18n: { name: {}, description: {} } };
  const tr = { name: { ...(ed.i18n?.name || {}) }, description: { ...(ed.i18n?.description || {}) } };
  const langs = () => [...new Set([...Object.keys(tr.name), ...Object.keys(tr.description)])];
  const langName = (code) => (window.LANGUAGES || []).find(([c]) => c === code)?.[1] || code;
  box.innerHTML = `<div class="card stack owner-panel">
    <div class="row"><h3 class="grow" style="margin:0">${t('your_place')}</h3><a class="link" href="/docs/studio" data-link>${t('studio_docs')}</a></div>
    <span class="muted">${t('edit_in_studio')}</span>
    <form class="stack" id="pe">
      <label class="stack" style="gap:6px"><span class="muted">${t('place_name')}</span><input name="name" maxlength="60" required value="${esc(ed.name)}"></label>
      <label class="stack" style="gap:6px"><span class="muted">${t('place_description')}</span><textarea name="description" maxlength="1000" rows="4">${esc(ed.description)}</textarea></label>
      <div class="stack" style="gap:8px"><span class="muted">${t('translations')}</span><div class="stack" id="trs" style="gap:8px"></div>
        <select id="addlang"><option value="">${t('add_language')}</option>${(window.LANGUAGES || []).map(([c, n]) => `<option value="${c}">${esc(n)}</option>`).join('')}</select></div>
      <div class="row" style="flex-wrap:wrap;gap:14px;align-items:flex-end">
        <label class="stack" style="gap:6px"><span class="muted">${t('who_can_play')}</span>
          <select name="visibility">${vis.map((v) => `<option value="${v}" ${p.visibility === v ? 'selected' : ''}>${t('vis_' + v)}</option>`).join('')}</select></label>
        <label class="stack" style="gap:6px"><span class="muted">${t('max_players')}</span>
          <input name="max_players" type="number" min="1" max="30" value="${p.max_players || 10}" style="width:110px"></label>
        <label class="radio"><input type="checkbox" name="comments" ${p.comments_enabled ? 'checked' : ''}>${t('comments_on')}</label>
      </div>
      <button class="btn">${t('save')}</button>
    </form>
    <div class="stack" style="gap:8px"><span class="muted">${t('covers')}</span>
      <div class="row covers" style="flex-wrap:wrap;gap:14px">
        <label class="cover-pick wide"><img src="${esc(p.cover)}" alt=""><span>${t('cover_wide')}</span><input type="file" accept="image/png,image/jpeg" data-kind="wide" hidden></label>
        <label class="cover-pick square"><img src="${esc(p.cover_square || p.cover)}" alt=""><span>${t('cover_square')}</span><input type="file" accept="image/png,image/jpeg" data-kind="square" hidden></label>
      </div></div>
    <div id="pstats"><div class="loader"><i></i></div></div></div>`;
  const drawTr = () => {
    $('#trs', box).innerHTML = langs().map((code) => `<div class="row tr-row" data-lang="${code}"><b class="lang-tag">${esc(langName(code))}</b>
      <input class="grow" data-k="name" maxlength="60" placeholder="${t('place_name')}" value="${esc(tr.name[code] || '')}">
      <input class="grow" data-k="description" maxlength="1000" placeholder="${t('place_description')}" value="${esc(tr.description[code] || '')}">
      <button type="button" class="btn small ghost" data-rm="${code}">✕</button></div>`).join('') || `<span class="muted" style="font-size:14px">${t('no_translations')}</span>`;
    $('#trs', box).querySelectorAll('input').forEach((i) => i.addEventListener('input', () => {
      const code = i.closest('[data-lang]').dataset.lang;
      tr[i.dataset.k][code] = i.value;
    }));
    $('#trs', box).querySelectorAll('[data-rm]').forEach((b) => b.addEventListener('click', () => {
      delete tr.name[b.dataset.rm];
      delete tr.description[b.dataset.rm];
      drawTr();
    }));
  };
  drawTr();
  $('#addlang', box).addEventListener('change', (e) => {
    const code = e.target.value;
    e.target.value = '';
    if (code && !langs().includes(code)) { tr.name[code] = ''; drawTr(); }
  });
  $('#pe', box).addEventListener('submit', async (e) => {
    e.preventDefault();
    const f = e.target;
    const clean = (o) => Object.fromEntries(Object.entries(o).filter(([, v]) => v.trim() !== ''));
    try {
      await api('PATCH', `/api/studio/places/${encodeURIComponent(p.id)}`, {
        name: f.name.value, description: f.description.value,
        i18n: { name: clean(tr.name), description: clean(tr.description) },
        visibility: f.visibility.value, max_players: Number(f.max_players.value), comments_enabled: f.comments.checked,
      });
      toast(t('saved'));
      redraw();
    } catch (err) { toast(err.message, 'error'); }
  });
  // Covers: cropped to 16:9 or 1:1 here, like the app does, then uploaded.
  box.querySelectorAll('input[data-kind]').forEach((input) => input.addEventListener('change', async () => {
    const file = input.files[0];
    input.value = '';
    if (!file) return;
    try {
      const image = await cropImage(file, input.dataset.kind === 'wide' ? [800, 450] : [512, 512]);
      await api('POST', `/api/studio/places/${encodeURIComponent(p.id)}/cover`, { kind: input.dataset.kind, image });
      toast(t('saved'));
      redraw();
    } catch (err) { toast(err.message || t('bad_image'), 'error'); }
  }));
  try {
    const { stats: s } = await api('GET', `/api/studio/places/${encodeURIComponent(p.id)}/stats`);
    const hours = s.playtime_ms / 3600000;
    const tiles = [['st_visits', s.visits], ['st_players', s.unique_players], ['st_returning', s.returning_players],
      ['st_playtime', hours >= 1 ? hours.toFixed(1) + ' h' : Math.round(hours * 60) + ' min'],
      ['st_session', Math.round(s.avg_session_ms / 60000) + ' min'], ['st_now', s.playing], ['comments', s.comments]];
    const days = [];
    for (let i = 29; i >= 0; i--) {
      const d = new Date(Date.now() - i * 86400000).toISOString().slice(0, 10);
      days.push({ d, v: s.daily.find((x) => x.day === d)?.visits || 0 });
    }
    const max = Math.max(1, ...days.map((x) => x.v));
    $('#pstats', box).innerHTML = `<h3 style="margin:10px 0">${t('stats')}</h3><div class="tiles">${tiles.map(([k, v]) => `<div class="card tile"><span class="muted">${t(k)}</span><b>${esc(v)}</b></div>`).join('')}</div>
      <div class="muted" style="margin:14px 0 6px;font-weight:800">${t('visits_30')}</div>
      <div class="bars">${days.map((x) => `<i style="height:${Math.max(3, (x.v / max) * 100)}%" title="${x.d}: ${x.v}"></i>`).join('')}</div>`;
  } catch { $('#pstats', box).innerHTML = ''; }
}

// Reads an image file and center-crops it to w×h; returns base64 PNG without the prefix.
function cropImage(file, [w, h]) {
  return new Promise((resolve, reject) => {
    const img = new Image();
    img.onload = () => {
      const scale = Math.max(w / img.width, h / img.height);
      const sw = w / scale;
      const sh = h / scale;
      const c = document.createElement('canvas');
      c.width = w;
      c.height = h;
      c.getContext('2d').drawImage(img, (img.width - sw) / 2, (img.height - sh) / 2, sw, sh, 0, 0, w, h);
      URL.revokeObjectURL(img.src);
      resolve(c.toDataURL('image/png').split(',')[1]);
    };
    img.onerror = () => reject(new Error(t('bad_image')));
    img.src = URL.createObjectURL(file);
  });
}

function commentRow(c) {
  return `<div class="card comment" data-cid="${c.id}">${bust(c.author, 'small')}
    <div class="grow"><div class="row" style="gap:8px;flex-wrap:wrap"><a href="/u/${encodeURIComponent(c.author.username)}" data-link><b>${nameHtml(c.author)}</b></a><span class="muted" style="font-size:13px">${esc(ago(c.created_at))}</span></div>
      <p>${esc(c.body)}</p></div>
    <div class="stack" style="gap:4px;align-items:flex-end">
      ${c.can_delete ? `<button class="link" data-del="${c.id}">${t('delete')}</button>` : ''}
      ${c.author.id !== state.me.id ? `<button class="link danger" data-rep="${c.id}">${t('report')}</button>` : ''}</div></div>`;
}

async function commentsBlock(box, p) {
  const base = `/api/places/${encodeURIComponent(p.id)}/comments`;
  let list = [];
  let r;
  try { r = await api('GET', base); }
  catch {
    if (!box.isConnected) return;
    box.innerHTML = `<h2>${t('comments')}</h2><div class="catalog-message"><p>${t('comments_error')}</p><button class="btn small ghost">${t('retry')}</button></div>`;
    $('button', box).addEventListener('click', () => commentsBlock(box, p));
    return;
  }
  if (!box.isConnected) return;
  list = r.comments;
  const paint = () => {
    box.innerHTML = `<h2>${t('comments')}${list.length ? ` <span class="muted" style="font-size:18px">${list.length}${r.comments.length >= 30 ? '+' : ''}</span>` : ''}</h2>
      ${!r.enabled ? `<div class="empty">${t('comments_off')}</div>`
        : r.can_post ? `<form class="row" id="cf" style="margin-bottom:14px"><input name="text" class="grow" maxlength="500" required placeholder="${t('comment_placeholder')}"><button class="btn" aria-label="${t('send')}">${icon('send', 20)}</button></form>`
        : `<p class="muted">${t('comments_too_young')}</p>`}
      <div class="stack" id="cl">${list.length ? list.map(commentRow).join('') : r.enabled ? `<div class="empty">${t('no_comments')}</div>` : ''}</div>
      ${r.comments.length >= 30 ? `<button class="btn ghost" id="cmore" style="margin-top:12px">${t('load_more')}</button>` : ''}`;
    $('#cf', box)?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const input = e.target.text;
      try {
        const res = await api('POST', base, { text: input.value });
        list.unshift(res.comment);
        paint();
      } catch (err) { toast(err.message, 'error'); }
    });
    $('#cmore', box)?.addEventListener('click', async () => {
      r = await api('GET', base + '?before=' + list[list.length - 1].id);
      list = list.concat(r.comments);
      paint();
    });
    box.querySelectorAll('[data-del]').forEach((b) => b.addEventListener('click', async () => {
      if (!confirm(t('delete_comment_q'))) return;
      try { await api('DELETE', `${base}/${b.dataset.del}`); list = list.filter((c) => String(c.id) !== b.dataset.del); paint(); }
      catch (err) { toast(err.message, 'error'); }
    }));
    box.querySelectorAll('[data-rep]').forEach((b) => b.addEventListener('click', () => {
      const c = list.find((x) => String(x.id) === b.dataset.rep);
      reportDialog(c.author, { comment_id: c.id });
    }));
  };
  paint();
}

// --- studio on the website: your places and images (building happens in the app) ---

async function studioPage(root) {
  if (!state.me) { sessionStorage.setItem('after_login', '/studio'); return go('/login'); }
  root.innerHTML = `<div class="row section-head" style="flex-wrap:wrap"><div class="grow"><h1 style="margin:0">${t('studio')}</h1>
      <p class="muted" style="margin:6px 0 0">${t('studio_web_text')}</p></div>
      <a class="btn ghost" href="/docs/studio" data-link>${t('studio_docs')}</a></div>
    <h2>${t('my_places')}</h2><div class="stack" id="sp"><div class="loader"><i></i></div></div>
    <div class="row section-head" style="margin-top:30px"><h2 class="grow" style="margin:0">${t('my_images')}</h2>
      <label class="btn">${t('upload')}<input type="file" id="up" accept="image/png,image/jpeg" hidden></label></div>
    <div id="au" class="muted" style="margin:8px 0 14px"></div><div class="assets" id="as"></div>
    <div class="row section-head" style="margin-top:30px"><h2 class="grow" style="margin:0">${t('my_sounds')}</h2>
      <label class="btn">${t('upload')}<input type="file" id="ups" accept=".ogg,.mp3,.wav,audio/ogg,audio/mpeg,audio/wav" hidden></label></div>
    <div id="su" class="muted" style="margin:8px 0 14px"></div><div class="assets" id="snd"></div>
    <h2 style="margin-top:30px">${t('my_animations')}</h2><div class="stack" id="anims"></div>
    <div class="row section-head" style="margin-top:30px"><h2 class="grow" style="margin:0">${t('my_clothing')}</h2>
      <a class="btn ghost" href="/img/clothing_template.png" download>${t('cl_template')}</a>
      <label class="btn">+ ${t('cl_new')}<input type="file" id="upc" accept="image/png" hidden></label></div>
    <p class="muted" style="margin:0 0 14px">${t('cl_hint')}</p><div class="assets" id="cloth"></div>`;
  const vis = ['private', 'friends', 'public'];
  const loadPlaces = async () => {
    const { places } = await api('GET', '/api/studio/places');
    $('#sp').innerHTML = places.length ? places.map((p) => `<div class="card row studio-row">
        <a href="/place/${encodeURIComponent(p.id)}" data-link><img src="${esc(p.cover)}" alt=""></a>
        <div class="grow"><a href="/place/${encodeURIComponent(p.id)}" data-link><h3 style="margin:0">${esc(field(p, 'name'))}</h3></a>
          <span class="muted" style="font-size:14px">${esc(t('studio_line', p.visits, p.playing, ago(p.updated_at)))}</span>
          <a class="subtle-link studio-reward-link" href="/place/${encodeURIComponent(p.id)}#visit-rewards" data-link>${t('visit_rewards')} ${icon('arrow', 15)}</a></div>
        <select data-vis="${esc(p.id)}">${vis.map((v) => `<option value="${v}" ${p.visibility === v ? 'selected' : ''}>${t('vis_' + v)}</option>`).join('')}</select>
        <button class="btn small mint" data-play="auto" data-game="${esc(p.id)}">▶</button>
        <button class="link danger" data-delp="${esc(p.id)}">${t('delete')}</button></div>`).join('')
      : `<div class="empty">${t('no_my_places')}</div>`;
    $('#sp').querySelectorAll('[data-vis]').forEach((sel) => sel.addEventListener('change', async () => {
      try { await api('PATCH', `/api/studio/places/${encodeURIComponent(sel.dataset.vis)}`, { visibility: sel.value }); toast(t('saved')); }
      catch (e) { toast(e.message, 'error'); }
    }));
    $('#sp').querySelectorAll('[data-delp]').forEach((b) => b.addEventListener('click', async () => {
      if (!confirm(t('delete_place_q'))) return;
      try { await api('DELETE', `/api/studio/places/${encodeURIComponent(b.dataset.delp)}`); loadPlaces(); }
      catch (e) { toast(e.message, 'error'); }
    }));
  };
  const loadAssets = async () => {
    const { assets, usage } = await api('GET', '/api/assets');
    $('#au').textContent = t('asset_usage', usage.count, usage.max_count, (usage.bytes / 1048576).toFixed(1), Math.round(usage.max_bytes / 1048576));
    $('#as').innerHTML = assets.length ? assets.map((a) => `<div class="card asset">
        <img src="/api/assets/${esc(a.id)}" alt="" loading="lazy"><b title="${esc(a.name)}">${esc(a.name)}</b>
        <div class="row" style="gap:6px"><button class="btn small ghost grow" data-copy="asset://${esc(a.id)}">${t('copy_id')}</button>
          <button class="btn small ghost" data-dela="${esc(a.id)}" aria-label="${t('delete')}">✕</button></div></div>`).join('')
      : `<div class="empty">${t('no_images')}</div>`;
    $('#as').querySelectorAll('[data-copy]').forEach((b) => b.addEventListener('click', async () => {
      try { await navigator.clipboard.writeText(b.dataset.copy); toast(t('copied')); } catch { prompt('', b.dataset.copy); }
    }));
    $('#as').querySelectorAll('[data-dela]').forEach((b) => b.addEventListener('click', async () => {
      if (!confirm(t('delete_image_q'))) return;
      try { await api('DELETE', `/api/assets/${b.dataset.dela}`); loadAssets(); }
      catch (e) { toast(e.message, 'error'); }
    }));
  };
  // Sounds live beside images: same quota line, same copyable asset:// reference.
  const loadSounds = async () => {
    const { assets, usage } = await api('GET', '/api/assets?kind=sound');
    $('#su').textContent = t('sound_usage', usage.count, usage.max_count, (usage.bytes / 1048576).toFixed(1), Math.round(usage.max_bytes / 1048576));
    $('#snd').innerHTML = assets.length ? assets.map((a) => `<div class="card asset">
        <audio controls preload="none" src="/api/assets/${esc(a.id)}"></audio><b title="${esc(a.name)}">${esc(a.name)}</b>
        <div class="row" style="gap:6px"><button class="btn small ghost grow" data-copy="asset://${esc(a.id)}">${t('copy_id')}</button>
          <button class="btn small ghost" data-dels="${esc(a.id)}" aria-label="${t('delete')}">✕</button></div></div>`).join('')
      : `<div class="empty">${t('no_sounds')}</div>`;
    bindCopy($('#snd'));
    $('#snd').querySelectorAll('[data-dels]').forEach((b) => b.addEventListener('click', async () => {
      if (!confirm(t('delete_sound_q'))) return;
      try { await api('DELETE', `/api/assets/${b.dataset.dels}`); loadSounds(); }
      catch (e) { toast(e.message, 'error'); }
    }));
  };

  // Animations are recorded in the app; here they are listed, referenced and deleted.
  const loadAnims = async () => {
    const { animations } = await api('GET', '/api/animations');
    $('#anims').innerHTML = animations.length ? animations.map((a) => `<div class="card row studio-row">
        <div class="grow"><h3 style="margin:0">${esc(a.name)}</h3>
          <span class="muted" style="font-size:14px">${esc(t('anim_line', a.length.toFixed(1), t(a.loop ? 'anim_loop' : 'anim_once')))}</span></div>
        <button class="btn small ghost" data-copy="${esc(a.ref)}">${t('copy_id')}</button>
        <button class="link danger" data-delan="${a.id}">${t('delete')}</button></div>`).join('')
      : `<div class="empty">${t('no_animations')}</div>`;
    bindCopy($('#anims'));
    $('#anims').querySelectorAll('[data-delan]').forEach((b) => b.addEventListener('click', async () => {
      if (!confirm(t('delete_animation_q'))) return;
      try { await api('DELETE', `/api/animations/${b.dataset.delan}`); loadAnims(); }
      catch (e) { toast(e.message, 'error'); }
    }));
  };

  // Clothes you made: the card shows the front of the torso, the way the shop shows it.
  const loadCloth = async () => {
    const { items } = await api('GET', '/api/studio/clothing');
    $('#cloth').innerHTML = items.length ? items.map((c) => `<div class="card asset">
        <div class="cloth-tile" style="background-image:url('${esc(c.image)}')"></div>
        <b title="${esc(c.name)}">${esc(c.name)}</b>
        <span class="muted" style="font-size:13px">${c.price ? esc(t('cl_price_n', c.price)) : t('free')} · ${esc(t('cl_sales', c.sales))}</span>
        <div class="row" style="gap:6px"><button class="btn small ghost grow" data-cprice="${c.id}" data-now="${c.price}">${t('cl_set_price')}</button>
          <button class="btn small ghost" data-cdel="${c.id}" aria-label="${t('delete')}">✕</button></div></div>`).join('')
      : `<div class="empty">${t('no_clothing')}</div>`;
    $('#cloth').querySelectorAll('[data-cprice]').forEach((b) => b.addEventListener('click', () => {
      const bg = modal(`<h3>${t('cl_set_price')}</h3><p class="muted" style="margin:0">${t('cl_price_ask')}</p>
        <form class="stack" id="prf"><input name="price" type="number" min="0" step="1" value="${esc(b.dataset.now)}" autofocus>
          <div class="row" style="gap:8px"><button class="btn grow" type="submit">${t('save')}</button>
            <button class="btn ghost" type="button" data-close>${t('cancel')}</button></div></form>`);
      $('#prf', bg).addEventListener('submit', async (ev) => {
        ev.preventDefault();
        try {
          await api('PATCH', `/api/studio/clothing/${b.dataset.cprice}`, { price: Math.max(0, Number(new FormData(ev.target).get('price')) || 0) });
          bg.remove();
          loadCloth();
        } catch (e) { toast(e.message, 'error'); }
      });
    }));
    $('#cloth').querySelectorAll('[data-cdel]').forEach((b) => b.addEventListener('click', async () => {
      if (!confirm(t('delete_clothing_q'))) return;
      try { await api('DELETE', `/api/studio/clothing/${b.dataset.cdel}`); loadCloth(); }
      catch (e) { toast(e.message, 'error'); }
    }));
  };

  const readFile = (file) => new Promise((ok) => {
    const r = new FileReader();
    r.onload = () => ok(String(r.result).split(',')[1]);
    r.readAsDataURL(file);
  });

  $('#up').addEventListener('change', async (e) => {
    const file = e.target.files[0];
    e.target.value = '';
    if (!file) return;
    if (file.size > 2 * 1024 * 1024) return toast(t('image_too_big'), 'error');
    try { await api('POST', '/api/assets', { name: file.name.replace(/\.[^.]+$/, ''), image: await readFile(file) }); toast(t('uploaded')); loadAssets(); }
    catch (err) { toast(err.message, 'error'); }
  });

  $('#ups').addEventListener('change', async (e) => {
    const file = e.target.files[0];
    e.target.value = '';
    if (!file) return;
    if (file.size > 3 * 1024 * 1024) return toast(t('sound_too_big'), 'error');
    try { await api('POST', '/api/assets', { name: file.name.replace(/\.[^.]+$/, ''), sound: await readFile(file) }); toast(t('uploaded')); loadSounds(); }
    catch (err) { toast(err.message, 'error'); }
  });

  // Making a shirt: the picture is the template, painted anywhere; the rest is a name,
  // what it sells for, and what the making itself is paid with.
  $('#upc').addEventListener('change', async (e) => {
    const file = e.target.files[0];
    e.target.value = '';
    if (!file) return;
    const image = await readFile(file);
    const bg = modal(`<h3>${t('cl_new')}</h3><p class="muted" style="margin:0">${t('cl_make_cost')}</p>
      <form class="stack" id="clf"><input name="name" maxlength="40" required placeholder="${esc(t('cl_name'))}">
        <input name="price" type="number" min="0" step="1" value="0" placeholder="${esc(t('cl_price_field'))}">
        <label class="row" style="gap:8px"><input type="checkbox" name="orbs"> ${t('cl_pay_orbs')}</label>
        <div class="row" style="gap:8px"><button class="btn grow" type="submit">${t('cl_publish')}</button>
          <button class="btn ghost" type="button" data-close>${t('cancel')}</button></div></form>`);
    $('#clf', bg).addEventListener('submit', async (ev) => {
      ev.preventDefault();
      const f = new FormData(ev.target);
      const button = $('button[type=submit]', bg);
      button.disabled = true;
      try {
        await api('POST', '/api/studio/clothing', {
          name: f.get('name'), price: Math.max(0, Number(f.get('price')) || 0),
          currency: f.get('orbs') ? 'orbs' : 'pieces', image,
        });
        bg.remove();
        toast(t('cl_made'));
        loadCloth();
      } catch (err) { toast(err.message, 'error'); button.disabled = false; }
    });
  });

  await Promise.all([loadPlaces(), loadAssets(), loadSounds(), loadAnims(), loadCloth()]);
}

// Copy buttons: every list above has a reference worth copying into a script.
function bindCopy(box) {
  box.querySelectorAll('[data-copy]').forEach((b) => b.addEventListener('click', async () => {
    try { await navigator.clipboard.writeText(b.dataset.copy); toast(t('copied')); } catch { prompt('', b.dataset.copy); }
  }));
}

// Studio docs: markdown files next to the site, rendered with marked.
const DOC_PAGES = [['index', 'doc_start'], ['scripting', 'doc_scripting'], ['ui', 'doc_ui'], ['strings', 'doc_strings'], ['melt', 'doc_melt'], ['classes', 'doc_classes']];
let markedLib = null;
async function docsPage(root, page) {
  if (!DOC_PAGES.some(([p]) => p === page)) page = 'index';
  const [md, lib] = await Promise.all([
    fetch(`/docs/studio/${page}.md`).then((r) => (r.ok ? r.text() : Promise.reject(new Error(t('not_found'))))),
    markedLib || import('https://cdn.jsdelivr.net/npm/marked@18.0.14/lib/marked.esm.js'),
  ]);
  markedLib = lib;
  root.innerHTML = `<div class="docs"><aside class="card stack">${DOC_PAGES.map(([p, k]) =>
      `<a href="/docs/studio${p === 'index' ? '' : '/' + p}" data-link class="${p === page ? 'on' : ''}">${t(k)}</a>`).join('')}</aside>
    <article class="md">${lib.marked.parse(md)}</article></div>`;
  const art = $('.md', root);
  const slug = (s) => s.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');
  art.querySelectorAll('h2, h3').forEach((h) => { h.id = slug(h.textContent); });
  art.querySelectorAll('a[href]').forEach((a) => {
    const href = a.getAttribute('href');
    const doc = href.match(/^([a-z]+)\.md(#.*)?$/);
    if (doc) {
      a.setAttribute('href', `/docs/studio${doc[1] === 'index' ? '' : '/' + doc[1]}`);
      a.dataset.link = '';
    } else if (href.startsWith('#')) {
      a.addEventListener('click', (e) => { e.preventDefault(); $(href, art)?.scrollIntoView({ behavior: 'smooth' }); });
    } else if (/^https?:/.test(href)) {
      a.target = '_blank';
      a.rel = 'noopener';
    }
  });
}

// --- direct messages -------------------------------------------------------------

// Friends and chats are one section on the website: a switch on top of both pages.
function socialHeader(active) {
  return `<div class="row social-head"><h1 class="grow" style="margin:0">${t('friends')}</h1>
    <div class="segment">
      <a href="/friends/chats" data-link class="${active === 'chats' ? 'on' : ''}">${icon('messages', 18)}${t('chats')}<b class="count" data-count="messages" hidden></b></a>
      <a href="/friends" data-link class="${active === 'friends' ? 'on' : ''}">${icon('friends', 18)}${t('friends')}<b class="count" data-count="friends" hidden></b></a>
    </div></div>`;
}

async function messagesPage(root) {
  if (!state.me) { sessionStorage.setItem('after_login', '/friends/chats'); return go('/login'); }
  root.innerHTML = `${socialHeader('chats')}<div class="dm">
    <div class="dm-side stack">
      <div class="tabs"><button data-tab="chats" class="on">${t('chats')}</button><button data-tab="requests">${t('dm_requests')}</button></div>
      <div class="stack dm-list" id="convs"><div class="loader"><i></i></div></div></div>
    <div class="card dm-pane" id="pane"><div class="empty dm-empty">${icon('messages', 44)}<br>${t('pick_chat')}</div></div></div>`;
  let tab = 'chats';
  let convs = [];
  let current = null;
  let lastId = 0;

  const drawList = () => {
    root.querySelectorAll('[data-tab]').forEach((b) => b.classList.toggle('on', b.dataset.tab === tab));
    const reqs = convs.filter((c) => c.state === 'incoming');
    root.querySelector('[data-tab="requests"]').textContent = t('dm_requests') + (reqs.length ? ` (${reqs.length})` : '');
    const items = convs.filter((c) => (c.state === 'incoming') === (tab === 'requests'));
    $('#convs').innerHTML = items.length ? items.map((c) => `
      <button class="card row conv ${current && current.id === c.user.id ? 'on' : ''}" data-open="${c.user.id}">${bust(c.user)}
        <span class="grow"><b>${nameHtml(c.user)}</b><span class="muted preview">${c.last.from_me ? t('you') : ''}${esc(c.last.body)}</span></span>
        ${c.unread ? `<b class="count">${c.unread}</b>` : ''}</button>`).join('')
      : `<div class="empty">${t(tab === 'requests' ? 'no_dm_requests' : 'no_chats')}</div>`;
  };
  const loadList = async () => {
    const r = await api('GET', '/api/dm');
    convs = r.conversations;
    if ($('#convs')) drawList();
  };
  const bubble = (m) => `<div class="bubble ${m.from_me ? 'me' : ''}">${esc(m.body)}</div>`;
  const scrollDown = () => { const b = $('#msgs'); if (b) b.scrollTop = b.scrollHeight; };

  const open = async (user) => {
    current = user;
    lastId = 0;
    root.querySelector('.dm').classList.add('chat-open');
    drawList();
    $('#pane').innerHTML = '<div class="loader"><i></i></div>';
    const r = await api('GET', `/api/dm/${user.id}`);
    if (!current || current.id !== user.id) return;
    const u = r.user;
    let composer = '';
    if (!r.can_message) composer = `<div class="note">${t('dm_unavailable')}</div>`;
    else if (r.state === 'incoming') composer = `<div class="note">${esc(t('dm_request_from', u.display_name))}</div>
      <div class="row"><button class="btn ghost grow" id="decline">${t('decline')}</button><button class="btn mint grow" id="accept">${t('accept')}</button></div>`;
    else if (r.state === 'outgoing') composer = `<div class="note">${esc(t('dm_waiting', u.display_name))}</div>`;
    else composer = `${r.state === 'none' ? `<div class="note">${t('dm_first')}</div>` : ''}
      <form class="row" id="send"><input name="text" maxlength="500" placeholder="${t('type_message')}" autocomplete="off" required>
      <button class="btn" aria-label="${t('send')}">${icon('send', 20)}</button></form>`;
    $('#pane').innerHTML = `<div class="row dm-head"><button class="btn small ghost back" id="back">←</button>${bust(u)}
        <a class="grow" href="/u/${encodeURIComponent(u.username)}" data-link><b>${nameHtml(u)}</b><div>${status(u)}</div></a></div>
      <div class="msgs" id="msgs">${r.messages.map(bubble).join('')}</div>${composer}`;
    lastId = r.messages.length ? r.messages[r.messages.length - 1].id : 0;
    scrollDown();
    $('#back').addEventListener('click', () => { current = null; root.querySelector('.dm').classList.remove('chat-open'); drawList(); });
    $('#accept')?.addEventListener('click', async () => { await api('POST', `/api/dm/${u.id}/accept`); tab = 'chats'; await loadList(); open(u); });
    $('#decline')?.addEventListener('click', async () => {
      await api('POST', `/api/dm/${u.id}/decline`);
      current = null;
      $('#pane').innerHTML = `<div class="empty dm-empty">${t('pick_chat')}</div>`;
      root.querySelector('.dm').classList.remove('chat-open');
      loadList();
    });
    $('#send')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const input = e.target.text;
      const text = input.value.trim();
      if (!text) return;
      input.value = '';
      try {
        const res = await api('POST', `/api/dm/${u.id}`, { text });
        if (res.state !== 'open') open(u);
        else await poll();
        loadList();
      } catch (err) { toast(err.message, 'error'); input.value = text; }
    });
    pollCounts();
  };
  const poll = async () => {
    if (!current) return;
    const id = current.id;
    const r = await api('GET', `/api/dm/${id}?after=${lastId}`);
    if (!current || current.id !== id || !$('#msgs')) return;
    const fresh = r.messages.filter((m) => m.id > lastId);
    if (!fresh.length) return;
    $('#msgs').insertAdjacentHTML('beforeend', fresh.map(bubble).join(''));
    lastId = fresh[fresh.length - 1].id;
    scrollDown();
  };

  root.querySelectorAll('[data-tab]').forEach((b) => b.addEventListener('click', () => { tab = b.dataset.tab; drawList(); }));
  $('#convs').addEventListener('click', (e) => {
    const b = e.target.closest('[data-open]');
    if (!b) return;
    const c = convs.find((x) => x.user.id === Number(b.dataset.open));
    if (c) open(c.user);
  });
  await loadList();
  if (!root.isConnected) return;
  if (state.dmOpen) { const u = state.dmOpen; state.dmOpen = null; open(u); }
  const iv = setInterval(() => { loadList().catch(() => {}); poll().catch(() => {}); }, 3000);
  onLeave(() => clearInterval(iv), root);
}

// --- admin panel --------------------------------------------------------------

async function adminPage(root) {
  if (!isStaff()) return go('/');
  const owner = state.me.role === 'owner';
  let tab = sessionStorage.getItem('admin_tab') || 'overview';
  root.innerHTML = `<h1>${t('admin_panel')}</h1>
    <div class="tabs">${['overview', 'reports', 'users', 'servers', 'places_admin', 'adm_economy', 'adm_tickets'].map((k) => `<button data-tab="${k}">${t(k)}${k === 'adm_tickets' ? ' <b class="count" data-count="support" hidden></b>' : ''}</button>`).join('')}</div>
    <div id="admin" class="stack" style="margin-top:18px"></div>`;
  const box = $('#admin');
  const tabs = root.querySelectorAll('[data-tab]');
  const show = async () => {
    sessionStorage.setItem('admin_tab', tab);
    tabs.forEach((b) => b.classList.toggle('on', b.dataset.tab === tab));
    box.innerHTML = '…';
    try { await ({ overview, reports, users, servers, places_admin: placesAdmin, adm_economy: () => adminEconomy(box), adm_tickets: () => adminTickets(box) })[tab](); }
    catch (e) { box.innerHTML = `<div class="empty">${esc(e.message)}</div>`; }
  };
  tabs.forEach((b) => b.addEventListener('click', () => { tab = b.dataset.tab; show(); }));

  async function overview() {
    const [st, health] = await Promise.all([api('GET', '/api/admin/stats'), api('GET', '/api/health')]);
    const up = `${Math.floor(st.uptime / 3600)}h ${Math.floor((st.uptime % 3600) / 60)}m`;
    const tiles = [['st_users', st.users], ['st_new', st.new_today], ['st_active', st.active_today], ['st_online', st.online],
      ['st_servers', st.servers], ['st_playing', st.playing], ['st_banned', st.banned], ['st_uptime', up], ['st_memory', st.memory_mb + ' MB']];
    box.innerHTML = `<div class="tiles">${tiles.map(([k, v]) => `<div class="card tile"><span class="muted">${t(k)}</span><b>${esc(v)}</b></div>`).join('')}</div>
      <form class="card stack" id="ann"><h3>${t('announce')}</h3><input name="text" maxlength="200" required><button class="btn">${t('send')}</button></form>
      ${owner ? `<form class="card stack" id="gwf"><h3>🎁 ${t('gw_admin')}</h3>
        <input name="title" maxlength="60" placeholder="${t('gw_name')}" required>
        <div class="row" style="gap:8px"><input name="amount" type="number" min="1" max="1000000" placeholder="${t('gw_amount')}" required class="grow">
          <select name="currency"><option value="orbs">${t('gw_orbs')}</option><option value="pieces">${t('gw_pieces')}</option></select></div>
        <label class="muted">${t('gw_until')}<input name="ends" type="datetime-local" required></label>
        <button class="btn">${t('gw_start')}</button><button type="button" class="btn ghost" id="gwstop">${t('gw_stop')}</button></form>` : ''}
      ${owner ? `<form class="card stack" id="minv"><h3>${t('min_version')}</h3><span class="muted">${t('min_version_hint')}</span>
        <input name="version" value="${esc(health.min_client)}" pattern="\\d+\\.\\d+\\.\\d+" required><button class="btn ghost">${t('apply')}</button></form>` : ''}`;
    $('#gwf')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const f = e.target;
      try {
        await api('POST', '/api/admin/giveaway', { title: f.title.value, amount: Number(f.amount.value), currency: f.currency.value, ends_at: new Date(f.ends.value).getTime() });
        toast(t('saved')); giveawayBanner();
      } catch (ex) { toast(ex.message, 'error'); }
    });
    $('#gwstop')?.addEventListener('click', async () => {
      try { await api('DELETE', '/api/admin/giveaway'); toast(t('saved')); giveawayBanner(); } catch (ex) { toast(ex.message, 'error'); }
    });
    $('#ann').addEventListener('submit', async (e) => {
      e.preventDefault();
      try { await api('POST', '/api/admin/announce', { text: e.target.text.value }); e.target.reset(); toast(t('sent_ok')); }
      catch (err) { toast(err.message, 'error'); }
    });
    $('#minv')?.addEventListener('submit', async (e) => {
      e.preventDefault();
      try { await api('POST', '/api/admin/min-version', { version: e.target.version.value }); toast(t('saved')); }
      catch (err) { toast(err.message, 'error'); }
    });
  }

  async function reports() {
    const r = await api('GET', '/api/admin/reports');
    box.innerHTML = r.reports.length ? r.reports.map((x) => `<div class="card stack">
        <div class="row" style="flex-wrap:wrap">${x.target ? bust(x.target) : ''}
          <div class="grow">${x.target ? `<a href="/u/${encodeURIComponent(x.target.username)}" data-link><b>${nameHtml(x.target)}</b> <span class="muted">@${esc(x.target.username)}</span></a>` : '?'}
            <div class="muted" style="font-size:14px">${esc(t('r_' + x.reason))} · ${esc(t('reported_by', x.reporter ? x.reporter.display_name : '?'))} · ${esc(ago(x.created_at))}</div></div>
          <button class="btn small ghost" data-resolve="${x.id}">${t('resolve')}</button>
          ${x.target && !x.target.banned && x.target.role === 'user' ? `<button class="btn small danger" data-ban="${x.target.id}" data-rid="${x.id}">${t('ban')}</button>` : ''}</div>
        ${x.place ? `<div>${t('report_about_place')} <a href="/place/${encodeURIComponent(x.place.id)}" data-link><b>${esc(x.place.name)}</b></a></div>` : ''}
        ${x.comment ? `<blockquote class="quote">${esc(x.comment.body)}</blockquote><a class="muted" href="/place/${encodeURIComponent(x.comment.place_id)}" data-link>${t('report_open_place')}</a>` : ''}
        ${x.details ? `<p style="margin:0">${esc(x.details)}</p>` : ''}</div>`).join('') : `<div class="empty">${t('no_reports')}</div>`;
    box.querySelectorAll('[data-resolve]').forEach((b) => b.addEventListener('click', async () => {
      await api('POST', `/api/admin/reports/${b.dataset.resolve}/resolve`); reports();
    }));
    box.querySelectorAll('[data-ban]').forEach((b) => b.addEventListener('click', async () => {
      const reason = prompt(t('ban_reason'));
      if (reason === null) return;
      try {
        await api('POST', `/api/admin/users/${b.dataset.ban}`, { banned: true, reason });
        await api('POST', `/api/admin/reports/${b.dataset.rid}/resolve`);
        toast(t('done')); reports();
      } catch (e) { toast(e.message, 'error'); }
    }));
  }

  async function users(q = '') {
    const r = await api('GET', '/api/admin/users?q=' + encodeURIComponent(q));
    box.innerHTML = `<input id="uq" placeholder="${t('search')}" value="${esc(q)}"><div class="stack" id="ul"></div>`;
    $('#ul').innerHTML = r.users.map((u) => {
      const canTouch = u.role !== 'owner' && (owner || u.role === 'user');
      return `<div class="card row admin-user">${bust(u)}
        <div class="grow"><a href="/u/${encodeURIComponent(u.username)}" data-link><b>${nameHtml(u)}</b> <span class="muted">@${esc(u.username)}</span></a>
          ${u.banned ? `<span class="badge banned">${t('banned_tag')}</span>` : ''}
          <div class="muted" style="font-size:14px">${u.age != null ? esc(t('age_n', u.age)) + ' · ' : ''}${u.playing ? esc(t('playing', field(u.playing, 'server_name'))) : esc(t('last_seen', ago(u.last_seen)))}${u.ban_reason ? ' · ' + esc(u.ban_reason) : ''}</div></div>
        ${canTouch ? `<div class="row" style="flex-wrap:wrap;gap:6px;justify-content:flex-end">
          ${u.playing ? `<button class="btn small ghost" data-kick="${u.id}">${t('kick')}</button>` : ''}
          <button class="btn small ghost" data-reset="${u.id}">${t('reset_profile')}</button>
          ${u.age != null ? `<button class="btn small ghost" data-resetbd="${u.id}">${t('admin_reset_bd')}</button>` : ''}
          ${owner ? `<button class="btn small ghost" data-role="${u.id}" data-to="${u.role === 'admin' ? 'user' : 'admin'}">${t(u.role === 'admin' ? 'remove_admin' : 'make_admin')}</button>` : ''}
          <button class="btn small ${u.banned ? 'mint' : 'danger'}" data-ban="${u.id}" data-to="${u.banned ? 0 : 1}">${t(u.banned ? 'unban' : 'ban')}</button></div>` : ''}
      </div>`;
    }).join('');
    let timer;
    $('#uq').addEventListener('input', (e) => { clearTimeout(timer); timer = setTimeout(() => users(e.target.value.trim()), 300); });
    const act = async (fn) => { try { await fn(); toast(t('done')); users($('#uq').value.trim()); } catch (e) { toast(e.message, 'error'); } };
    box.querySelectorAll('[data-ban]').forEach((b) => b.addEventListener('click', () => act(async () => {
      const banned = b.dataset.to === '1';
      const reason = banned ? prompt(t('ban_reason')) ?? '' : '';
      await api('POST', `/api/admin/users/${b.dataset.ban}`, { banned, reason });
    })));
    box.querySelectorAll('[data-role]').forEach((b) => b.addEventListener('click', () => act(() => api('POST', `/api/admin/users/${b.dataset.role}`, { role: b.dataset.to }))));
    box.querySelectorAll('[data-reset]').forEach((b) => b.addEventListener('click', () => act(() => api('POST', `/api/admin/users/${b.dataset.reset}`, { reset_profile: true }))));
    box.querySelectorAll('[data-kick]').forEach((b) => b.addEventListener('click', () => act(() => api('POST', '/api/admin/kick', { user_id: Number(b.dataset.kick) }))));
    box.querySelectorAll('[data-resetbd]').forEach((b) => b.addEventListener('click', () => act(() => api('POST', `/api/admin/users/${b.dataset.resetbd}`, { reset_birthdate: true }))));
  }

  async function servers() {
    const r = await api('GET', '/api/admin/servers');
    box.innerHTML = r.servers.length ? r.servers.map((s) => `<div class="card stack">
        <div class="row"><div class="grow"><h3>${esc(field(s, 'name'))}</h3><span class="muted">#${esc(s.id)} · ${s.players}/${s.max_players}</span></div>
        <button class="btn small danger" data-close="${esc(s.id)}">${t('close_server')}</button></div>
        <div class="row" style="flex-wrap:wrap;gap:8px">${s.players_list.map((p) => `<span class="pill">${esc(p.display_name)} <button class="btn small ghost" data-kick="${p.id}">${t('kick')}</button></span>`).join('')}</div>
      </div>`).join('') : `<div class="empty">${t('no_live')}</div>`;
    box.querySelectorAll('[data-close]').forEach((b) => b.addEventListener('click', async () => {
      await api('POST', `/api/admin/servers/${encodeURIComponent(b.dataset.close)}/close`); toast(t('done')); servers();
    }));
    box.querySelectorAll('[data-kick]').forEach((b) => b.addEventListener('click', async () => {
      await api('POST', '/api/admin/kick', { user_id: Number(b.dataset.kick) }); toast(t('done')); servers();
    }));
  }

  async function placesAdmin() {
    const r = await api('GET', '/api/places');
    box.innerHTML = r.places.map((p) => `<form class="card stack" data-place="${esc(p.id)}"><h3>${esc(p.name)}</h3>
      <label class="muted">${t('name_en')}<input name="name" value="${esc(p.name)}"></label>
      <label class="muted">${t('name_ru')}<input name="name_ru" value="${esc(p.name_ru)}"></label>
      <label class="muted">${t('desc_en')}<input name="description" value="${esc(p.description)}"></label>
      <label class="muted">${t('desc_ru')}<input name="description_ru" value="${esc(p.description_ru)}"></label>
      <button class="btn">${t('save')}</button></form>`).join('');
    box.querySelectorAll('[data-place]').forEach((f) => f.addEventListener('submit', async (e) => {
      e.preventDefault();
      try { await api('PATCH', `/api/admin/places/${encodeURIComponent(f.dataset.place)}`, Object.fromEntries(new FormData(f))); toast(t('saved')); }
      catch (err) { toast(err.message, 'error'); }
    }));
  }

  show();
}

// --- router -----------------------------------------------------------------

function setLang(code) {
  if (!LANG_CODES.has(code)) return;
  state.lang = code;
  localStorage.setItem('lang', code);
  render({ resetScroll: false });
  $('#langsel')?.focus({ preventScroll: true });
}

function go(path, { replace = false } = {}) {
  const url = new URL(path, location.href);
  if (url.origin !== location.origin) return;
  history[replace ? 'replaceState' : 'pushState']({}, '', url);
  return render({ focus: true });
}

// The owner's giveaway, on top of every page while it runs (and a day after, with the winner).
let gwTimer = 0;
let gwRequest = 0;
async function giveawayBanner() {
  const request = ++gwRequest;
  const revision = viewRevision;
  let el = $('#gw');
  if (!el) {
    el = document.createElement('div');
    el.id = 'gw';
    $('#app').before(el);
  }
  let g = null;
  try { g = (await api('GET', '/api/giveaway')).giveaway; } catch { /* no banner */ }
  if (revision !== viewRevision || request !== gwRequest) return;
  clearInterval(gwTimer);
  if (!g || location.pathname !== '/') { el.innerHTML = ''; return; }
  const prize = `${g.amount.toLocaleString()} ${t(g.currency === 'pieces' ? 'gw_pieces' : 'gw_orbs')}`;
  const left = () => {
    const s = Math.max(0, Math.floor((g.ends_at - Date.now()) / 1000));
    const d = Math.floor(s / 86400), h = Math.floor((s % 86400) / 3600), m = Math.floor((s % 3600) / 60);
    const [ud, uh, um, us] = state.lang === 'ru' ? ['д', 'ч', 'м', 'с'] : ['d', 'h', 'm', 's'];
    return d > 0 ? `${d}${ud} ${h}${uh}` : h > 0 ? `${h}${uh} ${m}${um}` : `${m}${um} ${s % 60}${us}`;
  };
  const action = g.done
    ? `<b>${g.winner ? `${t('gw_won')}: <a href="/u/${encodeURIComponent(g.winner.username)}" data-link>${nickHtml(g.winner)}</a>` : t('gw_nobody')}</b>`
    : g.entered ? `<span class="btn small ghost" style="pointer-events:none">✓ ${t('gw_in')}</span>`
    : `<button class="btn small mint" id="gw-enter">${t('gw_enter')}</button>`;
  el.innerHTML = `<div class="card row" style="margin:12px auto 0;max-width:1180px;gap:14px;flex-wrap:wrap;border:2px solid var(--accent)">
    <div class="grow"><div class="muted" style="font-size:13px;font-weight:800;letter-spacing:.5px">🎁 ${t('gw_title').toUpperCase()}</div>
      <b style="font-size:20px">${esc(g.title)}</b>
      <div class="muted">${t('gw_prize')}: <b style="color:var(--mint)">${prize}</b> · ${g.entries} ${t('gw_people')}${g.done ? '' : ` · ${t('gw_left')}: <b id="gw-left">${left()}</b>`}</div>
      ${g.done || g.entered ? '' : `<div class="muted" style="font-size:13px">${t('gw_need_email')}</div>`}</div>
    ${action}</div>`;
  if (!g.done) gwTimer = setInterval(() => {
    const l = $('#gw-left');
    if (l) l.textContent = left();
    if (Date.now() > g.ends_at + 6000) giveawayBanner();
  }, 1000);
  $('#gw-enter')?.addEventListener('click', async () => {
    if (!state.me) { sessionStorage.setItem('after_login', location.pathname); return go('/login'); }
    try { await api('POST', '/api/giveaway/enter'); giveawayBanner(); } catch (e) { toast(e.message, 'error'); }
  });
}

async function render({ focus = false, resetScroll = true } = {}) {
  const path = location.pathname;
  const revision = ++viewRevision;
  cleanups.forEach((fn) => fn());
  cleanups = [];
  document.documentElement.lang = state.lang;
  renderNav(path);
  pollCounts();
  if (path === '/') giveawayBanner();
  else { clearInterval(gwTimer); $('#gw')?.replaceChildren(); }
  const old = $('#app');
  const root = document.createElement('main');
  root.id = 'app';
  root.tabIndex = -1;
  root.innerHTML = `<div class="loader" role="status" aria-label="${t('loading_view')}"><i></i></div>`;
  old.replaceWith(root);
  if (resetScroll) window.scrollTo(0, 0);
  try {
    if (path.startsWith('/messages') || path.startsWith('/friends/chats')) await messagesPage(root);
    else if (path.startsWith('/u/')) await profilePage(root, decodeURIComponent(path.slice(3)));
    else if (path === '/communities') await communitiesPage(root);
    else if (path.startsWith('/c/')) await communityPage(root, Number(path.slice(3)));
    else if (path.startsWith('/place/')) await placePage(root, decodeURIComponent(path.slice(7)));
    else if (path === '/admin') await adminPage(root);
    else if (path === '/studio') await studioPage(root);
    else if (path.startsWith('/docs/studio')) await docsPage(root, path.split('/')[3] || 'index');
    else if (Object.hasOwn(SHOP_ROUTES, path)) await SHOP_ROUTES[path](root);
    else await (Object.hasOwn(pages, path) ? pages[path] : pages['/'])(root);
  } catch (e) {
    if (revision !== viewRevision) return;
    if (!state.me && (path.startsWith('/place/') || path === '/discover')) return loginForCurrentPage();
    root.innerHTML = `<section class="catalog-message route-error"><h1>${t('place_load_error')}</h1>
      <p>${esc(e.message)}</p><div class="hero-actions"><button type="button" class="btn" data-retry>${t('retry')}</button>
      <a class="btn ghost" href="/" data-link>${t('home')}</a></div></section>`;
    $('[data-retry]', root).addEventListener('click', () => render({ focus: true }));
  }
  if (revision !== viewRevision) return;
  const title = $('h1', root)?.textContent?.trim();
  document.title = title ? `${title} · Meltiew` : 'Meltiew';
  if (focus && !root.contains(document.activeElement)) root.focus({ preventScroll: true });
}

function siteClick(e) {
  document.querySelectorAll('.nav-more[open]').forEach((menu) => { if (!menu.contains(e.target)) menu.open = false; });
  const link = e.target.closest('[data-link]');
  if (link && !e.defaultPrevented && e.button === 0 && !e.metaKey && !e.ctrlKey && !e.shiftKey && !e.altKey &&
    !link.hasAttribute('download') && (!link.target || link.target === '_self')) {
    const href = link.getAttribute('href');
    if (!href || !href.startsWith('/') || href.startsWith('//')) return;
    e.preventDefault();
    return go(href);
  }
  const play = e.target.closest('[data-play]');
  if (play) launch(play.dataset.play, play.dataset.game);
}
document.addEventListener('click', siteClick);
document.addEventListener('keydown', (e) => {
  const summary = e.target.closest('.nav-more > summary');
  if (summary && (e.key === 'Enter' || e.key === ' ')) {
    e.preventDefault();
    if (!e.repeat) summary.parentElement.open = !summary.parentElement.open;
    return;
  }
  if (e.key !== 'Escape') return;
  const menu = e.target.closest('.nav-more[open]');
  if (!menu) return;
  menu.open = false;
  $('summary', menu).focus();
});
window.addEventListener('popstate', () => render({ focus: true }));

(async () => {
  if (state.token) {
    try {
      const r = await api('GET', '/api/me');
      state.me = r.user;
      if (r.daily_bonus) setTimeout(() => toast(t('daily_bonus', r.daily_bonus)), 600);
    } catch { state.me = null; }
  }
  await render();
  askBirthdate();
})();
