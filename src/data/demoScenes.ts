import type { TranslateProvider } from '../utils/bilinguaxEngine';

export interface BilingualEntry {
  id: string;
  en: string;
  zhGoogle: string;
  zhBing: string;
}

export interface XPostItem extends BilingualEntry {
  author: string;
  handle: string;
  timestamp: string;
  avatar: string;
  replies: string;
  reposts: string;
  likes: string;
  hasVideo?: boolean;
  subtitle?: BilingualEntry;
}

export interface YouTubeCue extends BilingualEntry {
  startSec: number;
  endSec: number;
  timeLabel: string;
}

export interface ArticleBlock extends BilingualEntry {
  tagName: 'h1' | 'h2' | 'p' | 'blockquote' | 'span' | 'div';
  kind: 'article_heading' | 'article_body' | 'short_label';
  insideMainContent: boolean;
}

export const X_NAV_LABELS = ['Home', 'Explore', 'Notifications', 'Bookmarks', 'Profile', 'More'];

export const X_POSTS: XPostItem[] = [
  {
    id: 'x-post-1',
    author: 'Claire Lin',
    handle: '@clairelin_dev',
    timestamp: '2h',
    avatar: '/src/assets/images/x_avatar_alice_1797997094942.jpg',
    en: 'The best browser extensions respect your reading flow. Never overwrite the original English sentence when a clean bilingual paragraph underneath works ten times better.',
    zhGoogle: '最好的瀏覽器擴充功能會尊重你的閱讀節奏。當底下能優雅地加上一段雙語翻譯時，千萬別直接覆蓋原本的英文句子，這樣效果好上十倍。',
    zhBing: '最優秀的瀏覽器擴充程式懂得尊重你的閱讀節奏。當下方能附加一段清晰的雙語段落時，切勿直接取代原本的英文句子，效果要好上十倍。',
    replies: '42',
    reposts: '188',
    likes: '1.4K',
    hasVideo: true,
    subtitle: {
      id: 'x-sub-1',
      en: 'Keep buttons untouched and focus only on actual posts and captions.',
      zhGoogle: '不要動按鈕文字，只專注於真正的貼文內容和影片字幕。',
      zhBing: '保持按鈕文字不變，僅專注於實際的貼文與字幕內容。',
    },
  },
  {
    id: 'x-post-2',
    author: 'Marcus Chen',
    handle: '@marcusbuilds',
    timestamp: '5h',
    avatar: '/src/assets/images/x_avatar_marcus_1797997099494.jpg',
    en: 'Filtering out short 2–5 word spans eliminates almost ninety percent of wasted translation requests and keeps dashboards calm.',
    zhGoogle: '過濾掉 2 到 5 個字的短片段，可以省下將近九成不必要的翻譯請求，也讓介面保持乾淨沉穩。',
    zhBing: '過濾掉僅有 2 至 5 個字的簡短區塊，能消除將近九成多餘的翻譯請求，讓畫面維持整潔安靜。',
    replies: '19',
    reposts: '76',
    likes: '624',
  },
  {
    id: 'x-post-3',
    author: 'Claire Lin',
    handle: '@clairelin_dev',
    timestamp: '9h',
    avatar: '/src/assets/images/x_avatar_alice_1797997094942.jpg',
    en: 'Shipping soon.',
    zhGoogle: '即將推出。',
    zhBing: '即將發佈。',
    replies: '8',
    reposts: '14',
    likes: '203',
  },
  {
    id: 'x-post-4',
    author: 'Marcus Chen',
    handle: '@marcusbuilds',
    timestamp: '1d',
    avatar: '/src/assets/images/x_avatar_marcus_1797997099494.jpg',
    en: 'Writing the content script in Dart 3 and compiling it to JavaScript gives you sound null safety without maintaining a fragile hand-written JS codebase.',
    zhGoogle: '用 Dart 3 撰寫內容腳本再編譯成 JavaScript，既能擁有健全的空值安全性，也不必維護脆弱的手寫 JS 程式碼庫。',
    zhBing: '使用 Dart 3 撰寫內容指令碼並編譯為 JavaScript，即可享有健全的空值安全性，無須維護脆弱的手寫 JS 專案。',
    replies: '31',
    reposts: '112',
    likes: '918',
  },
];

export const X_TRENDING = [
  { topic: 'Technology', title: 'Chrome Manifest V3', posts: '14.2K posts' },
  { topic: 'Open Source', title: 'Dart Web Compilers', posts: '4.8K posts' },
  { topic: 'Design', title: 'Bilingual Typography', posts: '2.1K posts' },
];

export const YOUTUBE_META = {
  title: 'Building a Calm Bilingual Subtitle Reader with Dart 3',
  channel: 'Engineering Craft',
  subscribers: '128K subscribers',
  views: '48,312 views',
  date: 'Mar 14, 2026',
  thumbnail: '/src/assets/images/youtube_tech_thumb_1797997098463.jpg',
  description: {
    id: 'yt-desc-1',
    en: 'In this walkthrough we examine how MutationObserver tracks dynamic subtitle nodes on YouTube without translating menus, buttons, or short timestamp labels.',
    zhGoogle: '在本教學中，我們會檢視如何使用 MutationObserver 追蹤 YouTube 上的動態字幕節點，同時避免翻譯選單、按鈕或簡短的時間戳記標籤。',
    zhBing: '在這段示範中，我們將探討如何利用 MutationObserver 追蹤 YouTube 的動態字幕節點，而不去翻譯選單、按鈕或簡短的時間標籤。',
  },
  comments: [
    {
      id: 'yt-cmt-1',
      author: 'Kevin Wu',
      time: '3 hours ago',
      en: 'Finally an extension that appends Traditional Chinese cleanly beneath the video captions instead of replacing the English audio transcript.',
      zhGoogle: '終於有一款擴充功能能把繁體中文乾淨地附加在影片字幕下方，而不是把原本的英文逐字稿整個覆蓋掉。',
      zhBing: '終於有一套擴充程式能將繁體中文清晰地附加於影片字幕下方，而不會取代原本的英文內容。',
    },
    {
      id: 'yt-cmt-2',
      author: 'Sophia Patel',
      time: '1 day ago',
      en: 'Great video.',
      zhGoogle: '很棒的影片。',
      zhBing: '非常棒的影片。',
    },
  ],
};

export const YOUTUBE_CUES: YouTubeCue[] = [
  {
    id: 'yt-cue-1',
    startSec: 0,
    endSec: 5,
    timeLabel: '00:00',
    en: 'Today we are building a lightweight bilingual extension that never hides the original English text.',
    zhGoogle: '今天我們要打造一款輕量的雙語擴充功能，而且它絕對不會隱藏原本的英文文字。',
    zhBing: '今天我們要打造一個輕巧的雙語擴充程式，永遠不會隱藏原本的英文內容。',
  },
  {
    id: 'yt-cue-2',
    startSec: 5,
    endSec: 10,
    timeLabel: '00:05',
    en: 'Wait a second.',
    zhGoogle: '等一下。',
    zhBing: '請稍等一下。',
  },
  {
    id: 'yt-cue-3',
    startSec: 10,
    endSec: 16,
    timeLabel: '00:10',
    en: 'Notice how YouTube updates each caption segment inside the player container every few seconds.',
    zhGoogle: '請注意 YouTube 每隔幾秒就會在播放器容器內更新每一個字幕片段。',
    zhBing: '請留意 YouTube 如何每隔幾秒便在播放器容器裡更新各個字幕區段。',
  },
  {
    id: 'yt-cue-4',
    startSec: 16,
    endSec: 22,
    timeLabel: '00:16',
    en: 'Instead of translating the whole page, our Dart observer watches only the caption layer and appends a clean sibling element.',
    zhGoogle: '我們的 Dart 觀察器不會翻譯整個網頁，而是只監聽字幕圖層，並在旁邊附加一個乾淨的同層元素。',
    zhBing: '我們的 Dart 監測器不會翻譯整張網頁，而是專注於字幕圖層，並附加一個整潔的相鄰元素。',
  },
  {
    id: 'yt-cue-5',
    startSec: 22,
    endSec: 28,
    timeLabel: '00:22',
    en: 'That way you can listen in English, glance at Traditional Chinese when needed, and read at natural speed.',
    zhGoogle: '這樣一來，你就可以邊聽英文、需要時瞥一眼繁體中文，以最自然的節奏閱讀與觀看。',
    zhBing: '如此一來，你便能以英文聆聽、必要時參考繁體中文，用最自然的步調閱讀理解。',
  },
];

export const ARTICLE_COVER = '/src/assets/images/article_cover_1797997099775.jpg';

export const ARTICLE_NAV_LINKS = ['Essays', 'Notes', 'Archive', 'About'];

export const ARTICLE_BLOCKS: ArticleBlock[] = [
  {
    id: 'art-h1',
    tagName: 'h1',
    kind: 'article_heading',
    insideMainContent: true,
    en: 'Designing Bilingual Reading Interfaces That Stay Out of the Way',
    zhGoogle: '設計不干擾閱讀的雙語閱讀介面',
    zhBing: '打造不干擾理解的雙語閱讀介面',
  },
  {
    id: 'art-short-1',
    tagName: 'span',
    kind: 'short_label',
    insideMainContent: true,
    en: 'Read more here',
    zhGoogle: '在此閱讀更多',
    zhBing: '於此查看更多',
  },
  {
    id: 'art-p1',
    tagName: 'p',
    kind: 'article_body',
    insideMainContent: true,
    en: 'Traditional full-page translators often break mental models because they delete the source language altogether. Readers who understand most English sentences lose nuance, terminology, and direct connection to the author’s phrasing.',
    zhGoogle: '傳統的全頁翻譯工具經常會破壞閱讀時的語境，因為它們會把原文直接刪除。對已經能讀懂大多數英文句子的讀者來說，這會讓人失去對細節、專有名詞與作者原話語氣的掌握。',
    zhBing: '傳統的整頁翻譯工具常會打斷閱讀理解，因為它們完全抹除了來源語言。對已能讀懂多數英文句子的讀者而言，這會使人錯失細微語意、專業術語以及與作者原文的直接連結。',
  },
  {
    id: 'art-quote',
    tagName: 'blockquote',
    kind: 'article_body',
    insideMainContent: true,
    en: 'When a translation appears directly beneath each original paragraph, your eyes treat it as an optional reference rather than a replacement.',
    zhGoogle: '當譯文直接出現在每個原文段落下方時，雙眼會將它視為可選的參考對照，而不是取代原文的內容。',
    zhBing: '當翻譯直接顯示於每一段原文之下時，視線自然會將其視為輔助參考，而非替代品。',
  },
  {
    id: 'art-p2',
    tagName: 'p',
    kind: 'article_body',
    insideMainContent: true,
    en: 'Equally important is knowing what not to translate. Buttons such as Share, Subscribe, or Next Page carry compact visual meaning that actually becomes harder to scan when duplicated in two languages.',
    zhGoogle: '同樣重要的是知道「哪些東西不應該翻譯」。像是 Share、Subscribe 或 Next Page 這類按鈕本身已有精簡的視覺意義，如果強制變成雙語反而會讓掃視變得更困難。',
    zhBing: '同樣關鍵的是辨別不需翻譯的內容。像是 Share、Subscribe 或 Next Page 這類按鈕本身具備清晰的視覺提示，若強行加上雙語反而會妨礙快速瀏覽。',
  },
  {
    id: 'art-short-2',
    tagName: 'div',
    kind: 'short_label',
    insideMainContent: true,
    en: 'Table of contents',
    zhGoogle: '目錄',
    zhBing: '內容大綱',
  },
  {
    id: 'art-p3',
    tagName: 'p',
    kind: 'article_body',
    insideMainContent: true,
    en: 'By restricting automatic translation to main article containers and enforcing a configurable minimum word count, readers get crisp Traditional Chinese context across long essays while keeping interfaces lightweight and predictable.',
    zhGoogle: '只要將自動翻譯限制在主要文章容器內，並套用可自訂的最低字數門檻，讀者就能在長篇文章裡獲得清晰的繁體中文對照，同時保持整體介面輕巧且可預期。',
    zhBing: '透過將自動翻譯限定於主要文章區塊，並設定可調整的最低字數規則，讀者既能在長文中享有清晰的繁體中文對照，也能讓瀏覽介面維持輕盈與穩定。',
  },
];

export const REFERENCE_TRANSLATIONS: Record<string, { google: string; bing: string }> = {};
for (const post of X_POSTS) {
  REFERENCE_TRANSLATIONS[post.en] = { google: post.zhGoogle, bing: post.zhBing };
  if (post.subtitle) {
    REFERENCE_TRANSLATIONS[post.subtitle.en] = {
      google: post.subtitle.zhGoogle,
      bing: post.subtitle.zhBing,
    };
  }
}
REFERENCE_TRANSLATIONS[YOUTUBE_META.description.en] = {
  google: YOUTUBE_META.description.zhGoogle,
  bing: YOUTUBE_META.description.zhBing,
};
for (const comment of YOUTUBE_META.comments) {
  REFERENCE_TRANSLATIONS[comment.en] = { google: comment.zhGoogle, bing: comment.zhBing };
}
for (const cue of YOUTUBE_CUES) {
  REFERENCE_TRANSLATIONS[cue.en] = { google: cue.zhGoogle, bing: cue.zhBing };
}
for (const block of ARTICLE_BLOCKS) {
  REFERENCE_TRANSLATIONS[block.en] = { google: block.zhGoogle, bing: block.zhBing };
}

export function getReferenceTranslation(text: string, provider: TranslateProvider): string | null {
  const entry = REFERENCE_TRANSLATIONS[text.trim()];
  if (!entry) return null;
  return provider === 'google' ? entry.google : entry.bing;
}

export const CUSTOM_TEST_PRESETS: Array<{ label: string; tagName: string; kind: 'custom_span' | 'article_body' | 'youtube_subtitle' | 'ui_control'; text: string }> = [
  {
    label: 'Short UI span (3 words)',
    tagName: 'span',
    kind: 'custom_span',
    text: 'Read more now',
  },
  {
    label: 'Borderline label (5 words)',
    tagName: 'div',
    kind: 'custom_span',
    text: 'Open settings in sidebar menu',
  },
  {
    label: 'Full paragraph',
    tagName: 'p',
    kind: 'article_body',
    text: 'Bilingual reading helps you pick up natural phrasing faster without pausing to open a dictionary.',
  },
  {
    label: 'Short subtitle line',
    tagName: 'span',
    kind: 'youtube_subtitle',
    text: 'Let us begin.',
  },
  {
    label: 'Button element',
    tagName: 'button',
    kind: 'ui_control',
    text: 'Subscribe to receive weekly engineering updates',
  },
];
