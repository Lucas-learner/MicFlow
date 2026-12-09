import { FALLBACK_VERSION, RELEASE_API_URL, RELEASES_URL, selectRelease } from './release.js';

const copy = {
  zh: {
    skip: '跳到主要内容', mainNav: '主导航', navFeatures: '特点', navModes: '连接方式', navQuickStart: '快速上手', navFaq: '常见问题',
    downloadShort: '下载 macOS 版', freeOpen: '免费开源', heroTitleA: '按一下麦克风，', heroTitleB: '直接开始语音输入',
    heroSubtitle: '把 DJI Mic Mini 发射器上的物理配对键，变成任意 macOS 全局快捷键。支持 USB 接收器与蓝牙直连，轻巧常驻菜单栏，开箱即用。',
    downloadLong: '下载 macOS 版', downloadNote: '.dmg · 自动获取最新正式版', allInstallers: '查看全部安装包', allInstallersIntel: '查看全部安装包（含 Intel 版本）', viewGithub: '前往 GitHub',
    heroFootnote: '专为 DJI Mic Mini 打造 · 免费开源（MIT）', interactiveDemo: '交互式体验', menuFile: '文件', menuEdit: '编辑',
    switchMode: '切换连接模式', switchShortcut: '切换快捷键', usb: 'USB 接收器', bluetooth: '蓝牙直连', pairButton: '短按配对键，体验语音输入',
    pairKey: '配对键', clickToTry: '点击体验按一下', idle: '待机：短按配对键开始说话', recording: (key) => `正在语音输入…（已触发 ${key}），再按一次结束`,
    usbNote: 'USB 优先 · 拔掉自动切换到蓝牙', bluetoothNote: '蓝牙已就绪 · 插入接收器自动切换',
    worksTitle: '完美搭配你常用的语音输入与效率工具', dictation: 'macOS 听写', anyShortcut: '任意支持快捷键的应用',
    featuresHeading: '一个按键，串起整个工作流', featuresIntro: '不改变自己，也不改变你习惯用的工具。',
    feature1Title: '插上走 USB，拔掉切蓝牙', feature1Body: '默认优先使用 DJI USB 接收器；外出没带接收器时，自动无缝切换为蓝牙直连。无论哪种方式，都能稳稳按一下开始、再按一下结束。', autoSwitch: '自动切换',
    feature2Title: '怎么顺手，就怎么录', feature2Body: '支持单键、组合键（如 ⌘ + ⇧ + Space），也支持右 Option、Fn 等常用触发键，完美贴合主流语音输入工具。', or: '或',
    feature3Title: '开箱即用，不打扰你的工作流', feature3Body: '无需额外安装改键工具或复杂组件。配好后关掉窗口即可静默常驻菜单栏，还支持开机自启、插入 USB 自动启动与中英文切换。', menuBarReady: '菜单栏已就绪',
    modesEyebrow: '连接方式', modesHeading: '两种连接方式，按你的桌面习惯选', modesIntro: '无需二选一，MicFlow 会替你自动衔接。', recommended: '推荐',
    usbTitle: 'USB 接收器', bluetoothTitle: '蓝牙直连', trigger: '按键触发', midStop: '边录边停', bestFor: '适合场景',
    usbTrigger: '稳定低延迟，即插即用', usbStop: '完全支持，直接使用接收器原生高质量音频', usbBest: '固定桌面办公、追求最省心稳定的日常使用',
    bluetoothTrigger: '发射器配对 Mac 蓝牙即可直接响应', bluetoothStop: '通过内置「MicFlow DJI Mic」完整支持', bluetoothBest: '移动办公、外出不想带 USB 接收器',
    quickHeading: '一分钟完成设置', quickIntro: '一次配置，之后只要按一下。', step1Title: '下载并安装',
    step1Body: '下载 .dmg 安装包，将 MicFlow.app 拖入「应用程序」文件夹后打开。', step2Title: '按引导开启权限',
    step2Body: '跟随应用内提示授权所需权限；若使用蓝牙直连，点击一次「安装麦克风」即可就绪。', step3Title: '录下快捷键，开说',
    step3Body: '录下你语音应用的触发键并测试通过。关掉窗口，以后短按发射器配对键就行。',
    securitySummary: '首次打开时遇到 macOS 安全提示？点这里查看解决步骤', unidentifiedTitle: '提示“无法验证开发者”',
    unidentifiedBody: '先尝试打开一次，然后前往「系统设置 → 隐私与安全性」，点击 MicFlow 旁的「仍要打开」即可。',
    damagedTitle: '提示“应用已损坏”', damagedBody: '确认是从本页或 GitHub Releases 下载后，在终端运行以下命令清除下载隔离标记并重新打开：', copy: '复制', copied: '命令已复制',
    faqHeading: '你可能还想知道', faq1Q: '支持哪些设备和系统？',
    faq1A: '支持 DJI Mic Mini（已实机验证 01.01.00.56 与 02.03.17.00 固件），需要 macOS 14（Sonoma）或更新版本。',
    faq2Q: '为什么只支持配对键，不支持短按电源键？', faq2A: '经实机测试，当前固件下短按发射器电源键不会向电脑发送按键信号，因此现版本仅映射配对键。更多技术调研记录可在 GitHub 仓库查看。', learnMore: '了解更多 →',
    faq3Q: 'USB 模式和蓝牙模式，在语音软件里怎么选麦克风？', faq3A: '使用 USB 接收器时，选择接收器自带的音频输入（通常显示为 Wireless Mic Rx）；仅在蓝牙直连时选择 MicFlow DJI Mic。',
    faq4Q: '应用免费吗？会上传我的录音或数据吗？', faq4A: '完全免费且基于 MIT 协议开源。所有按键监听与音频处理均在本地完成，不联网、不收集任何隐私数据。',
    ctaTitle: '准备好解放双手了吗？', ctaBody: '免费开源，立即下载 MicFlow for macOS。', githubRepo: 'GitHub 仓库', changelog: '更新日志',
    footerNote: '开源项目 · 欢迎在 GitHub 提交反馈', localPrivate: '本地运行，无需账户，不收集数据。',
  },
  en: {
    skip: 'Skip to main content', mainNav: 'Main navigation', navFeatures: 'Features', navModes: 'Modes', navQuickStart: 'Quick Start', navFaq: 'FAQ',
    downloadShort: 'Download', freeOpen: 'Free & Open Source', heroTitleA: 'Press your mic button.', heroTitleB: 'Start dictating.',
    heroSubtitle: 'Turn the physical link button on your DJI Mic Mini transmitter into any global macOS shortcut. Supports both USB receiver and direct Bluetooth in a lightweight menu bar app.',
    downloadLong: 'Download for macOS', downloadNote: '.dmg · Latest Release', allInstallers: 'View all downloads', allInstallersIntel: 'View all downloads (including Intel)', viewGithub: 'View on GitHub',
    heroFootnote: 'Built for DJI Mic Mini · Open Source (MIT)', interactiveDemo: 'Interactive demo', menuFile: 'File', menuEdit: 'Edit',
    switchMode: 'Switch connection mode', switchShortcut: 'Switch shortcut', usb: 'USB receiver', bluetooth: 'Direct Bluetooth', pairButton: 'Press the link button to try voice input',
    pairKey: 'Link button', clickToTry: 'Click to try a press', idle: 'Ready: press the link button to start speaking', recording: (key) => `Dictating… (${key} triggered). Press again to stop.`,
    usbNote: 'USB first · Automatically switches to Bluetooth when unplugged', bluetoothNote: 'Bluetooth ready · Automatically switches when USB is plugged in',
    worksTitle: 'Works seamlessly with your favorite voice & productivity apps', dictation: 'macOS Dictation', anyShortcut: 'Any shortcut-driven app',
    featuresHeading: 'One button. Your entire workflow.', featuresIntro: 'Keep your habits. Keep the tools you already love.',
    feature1Title: 'USB & Bluetooth, auto-switched', feature1Body: 'Uses your DJI USB receiver whenever plugged in, and seamlessly falls back to direct Bluetooth on the go — start and stop dictation reliably in either mode.', autoSwitch: 'Auto-switch',
    feature2Title: 'Record any shortcut', feature2Body: 'Map single keys, combos like ⌘ + ⇧ + Space, or common dictation triggers like Right Option and Fn.', or: 'or',
    feature3Title: 'Lightweight, native, and out of your way', feature3Body: 'No extra key-remappers or third-party runtimes required. Lives quietly in your menu bar with Launch at Login and USB plug-in auto-launch.', menuBarReady: 'Ready in your menu bar',
    modesEyebrow: 'CONNECTION MODES', modesHeading: 'Two ways to connect', modesIntro: 'No need to choose. MicFlow switches for you.', recommended: 'Recommended',
    usbTitle: 'USB receiver', bluetoothTitle: 'Direct Bluetooth', trigger: 'Trigger', midStop: 'Mid-recording stop', bestFor: 'Best for',
    usbTrigger: 'Fast, rock-solid plug-and-play', usbStop: 'Full support with native USB receiver audio', usbBest: 'Everyday desk setups with zero fuss',
    bluetoothTrigger: 'Connects directly to your paired transmitter', bluetoothStop: 'Supported via the built-in “MicFlow DJI Mic”', bluetoothBest: 'Working on the go without carrying a dongle',
    quickHeading: 'Up and running in a minute', quickIntro: 'Set it up once. Then just press and speak.', step1Title: 'Download & Install',
    step1Body: 'Grab the .dmg, drag MicFlow.app into Applications, and launch it.', step2Title: 'Grant Permissions',
    step2Body: 'Follow the in-app prompt to enable permissions. For direct Bluetooth, click “Install Microphone” once.', step3Title: 'Record & Speak',
    step3Body: 'Record your dictation shortcut, test it once, close the window, and trigger dictation right from your mic.',
    securitySummary: 'Blocked by macOS on first launch? Click for quick steps', unidentifiedTitle: '“Unidentified developer”',
    unidentifiedBody: 'Try opening once, then go to System Settings → Privacy & Security and click “Open Anyway” next to MicFlow.',
    damagedTitle: '“App is damaged”', damagedBody: 'After verifying your download is from GitHub Releases, clear the quarantine flag in Terminal and reopen:', copy: 'Copy', copied: 'Command copied',
    faqHeading: 'Questions, answered', faq1Q: 'Which devices and systems are supported?',
    faq1A: 'Built for DJI Mic Mini (verified on firmware 01.01.00.56 and 02.03.17.00), requiring macOS 14 (Sonoma) or later.',
    faq2Q: 'Why the link button instead of a short press on power?', faq2A: 'In hardware testing on current firmware, short-pressing the power button does not report an event to macOS, so MicFlow maps the link button. Technical notes are available on GitHub.', learnMore: 'Learn more →',
    faq3Q: 'Which microphone should I select in USB and Bluetooth modes?', faq3A: 'With the USB receiver, pick its native input (often shown as Wireless Mic Rx). Only select MicFlow DJI Mic when using direct Bluetooth.',
    faq4Q: 'Is it free? Are my recordings or data uploaded?', faq4A: 'Completely free and open source under the MIT License. Everything runs locally on your Mac with zero tracking or telemetry.',
    ctaTitle: 'Ready to go hands-free?', ctaBody: 'Free and open source. Download MicFlow for macOS today.', githubRepo: 'GitHub', changelog: 'Changelog',
    footerNote: 'Open-source project · Feedback welcome on GitHub', localPrivate: 'Runs locally. No account. No data collection.',
  },
};

const shortcuts = {
  zh: ['右 Option', 'Fn', '⌘ ⇧ Space'],
  en: ['Right Option', 'Fn', '⌘ ⇧ Space'],
};
let language = 'zh';
let mode = 'usb';
let shortcutIndex = 0;
let recording = false;
let toastTimer;

try {
  if (localStorage.getItem('micflow-language') === 'en') language = 'en';
} catch {}

const demo = document.querySelector('#demo');
const pairButton = document.querySelector('#pair-button');
const statusText = document.querySelector('#voice-status-text');
const languageToggle = document.querySelector('#language-toggle');
const releaseOptions = document.querySelector('#release-options');

function t(key) {
  return copy[language][key];
}

function updateDemo() {
  demo.dataset.mode = mode;
  demo.classList.toggle('is-recording', recording);
  pairButton.setAttribute('aria-pressed', String(recording));
  document.querySelectorAll('.mode-label').forEach((element) => { element.textContent = t(mode); });
  document.querySelectorAll('.shortcut-label').forEach((element) => { element.textContent = shortcuts[language][shortcutIndex]; });
  statusText.textContent = recording ? t('recording')(shortcuts[language][shortcutIndex]) : t('idle');
  document.querySelector('#connection-note').textContent = t(mode === 'usb' ? 'usbNote' : 'bluetoothNote');
}

function applyLanguage(nextLanguage) {
  language = nextLanguage;
  document.documentElement.lang = language === 'zh' ? 'zh-CN' : 'en';
  document.title = language === 'zh'
    ? 'MicFlow — 把 DJI Mic Mini 变成 macOS 语音快捷键'
    : 'MicFlow — Turn your DJI Mic Mini into a macOS dictation shortcut';
  document.querySelector('meta[name="description"]').content = t('heroSubtitle');
  document.querySelector('meta[property="og:title"]').content = document.title;
  document.querySelector('meta[property="og:description"]').content = t('heroSubtitle');
  document.querySelectorAll('[data-i18n]').forEach((element) => {
    const value = t(element.dataset.i18n);
    if (typeof value === 'string') element.textContent = value;
  });
  document.querySelectorAll('[data-i18n-aria]').forEach((element) => element.setAttribute('aria-label', t(element.dataset.i18nAria)));
  document.querySelectorAll('[data-i18n-title]').forEach((element) => { element.title = t(element.dataset.i18nTitle); });
  languageToggle.querySelectorAll('[data-language]').forEach((element) => {
    element.classList.toggle('language-current', element.dataset.language === language);
  });
  languageToggle.setAttribute('aria-label', language === 'zh' ? 'Switch to English' : '切换为简体中文');
  updateReleaseOptions();
  updateDemo();
  try { localStorage.setItem('micflow-language', language); } catch {}
}

function toggleRecording() {
  recording = !recording;
  updateDemo();
}

pairButton.addEventListener('click', toggleRecording);
document.querySelectorAll('.mode-toggle').forEach((button) => button.addEventListener('click', () => {
  mode = mode === 'usb' ? 'bluetooth' : 'usb';
  updateDemo();
}));
document.querySelectorAll('.shortcut-toggle').forEach((button) => button.addEventListener('click', () => {
  shortcutIndex = (shortcutIndex + 1) % shortcuts.zh.length;
  updateDemo();
}));
languageToggle.addEventListener('click', () => applyLanguage(language === 'zh' ? 'en' : 'zh'));

function showToast(message) {
  const toast = document.querySelector('#toast');
  clearTimeout(toastTimer);
  toast.textContent = message;
  toast.classList.add('visible');
  toastTimer = setTimeout(() => toast.classList.remove('visible'), 2200);
}

document.querySelector('#copy-command').addEventListener('click', async () => {
  const command = 'xattr -cr /Applications/MicFlow.app';
  try {
    await navigator.clipboard.writeText(command);
  } catch {
    const input = document.createElement('textarea');
    input.value = command;
    input.style.position = 'fixed';
    input.style.opacity = '0';
    document.body.append(input);
    input.select();
    document.execCommand('copy');
    input.remove();
  }
  showToast(t('copied'));
});

document.querySelectorAll('.faq-list details').forEach((details) => {
  details.addEventListener('toggle', () => {
    if (!details.open) return;
    document.querySelectorAll('.faq-list details[open]').forEach((other) => {
      if (other !== details) other.open = false;
    });
  });
});

function updateReleaseOptions(result) {
  releaseOptions.hidden = !result?.hasMultipleInstallers;
  if (result?.hasMultipleInstallers) {
    releaseOptions.textContent = t(result.hasIntelInstaller ? 'allInstallersIntel' : 'allInstallers');
  }
}

function applyRelease(result) {
  document.querySelectorAll('.js-version').forEach((element) => { element.textContent = result.version; });
  document.querySelectorAll('.js-download').forEach((element) => { element.href = result.downloadUrl; });
  updateReleaseOptions(result);
}

async function loadLatestRelease() {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 6000);
  try {
    const response = await fetch(RELEASE_API_URL, {
      headers: { Accept: 'application/vnd.github+json' },
      signal: controller.signal,
    });
    if (!response.ok) throw new Error(`GitHub API returned ${response.status}`);
    applyRelease(selectRelease(await response.json()));
  } catch {
    applyRelease(selectRelease(null));
  } finally {
    clearTimeout(timeout);
  }
}

applyLanguage(language);
applyRelease({ version: FALLBACK_VERSION, downloadUrl: RELEASES_URL, hasMultipleInstallers: false });
loadLatestRelease();
