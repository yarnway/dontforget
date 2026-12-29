String shortcutsText(String language, String key) {
  const labels = <String, List<String>>{
    'title': ['快捷键与录入语法', 'Keyboard Shortcuts & Syntax', 'ショートカットと入力構文'],
    'subtitle': [
      '在非输入焦点下可直接按单键快速切换视图或工具',
      'Press single keys outside text fields to switch views or tools',
      'テキスト入力外では単一キーでビューやツールを素早く切替できます',
    ],
    'paletteDesc': [
      '查看桌面端快捷键与智能录入语法',
      'View desktop shortcuts and smart capture syntax',
      'デスクトップのショートカットと入力構文を表示',
    ],
    'sectionNav': ['导航与检索', 'Navigation & Search', 'ナビゲーションと検索'],
    'sectionWorkflow': ['录入与工作流', 'Capture & Workflow', '入力とワークフロー'],
    'sectionSyntax': ['智能录入语法与缩放', 'Smart Syntax & Display', 'スマート構文と表示'],
    'cmdPalette': ['命令面板（含事项直达）', 'Command palette & task jump', 'コマンドパレット・タスク検索'],
    'searchTasks': ['打开全局搜索', 'Open global search', '全体検索を開く'],
    'switchViews': ['切换 今天 / 未来 / 全部 / 分类', 'Switch Today / Upcoming / All / Board', '今日 / 予定 / すべて / ボードを切替'],
    'closeOverlay': ['关闭搜索、侧栏或弹窗', 'Close search, panel or dialog', '検索・パネル・ダイアログを閉じる'],
    'newCapture': ['聚焦底部快速录入', 'Focus quick capture bar', 'クイック入力欄にフォーカス'],
    'focusMode': ['专注模式', 'Focus mode', '集中モード'],
    'priorityScan': ['检查并动态提升优先级', 'Scan & promote task urgency', '優先度をスキャンして昇格'],
    'dashboard': ['数据看板', 'Dashboard', 'ダッシュボード'],
    'studyReview': ['复习卡片 / 知识图谱 / 情境摘要', 'Review cards / Graph / Digest', '復習カード / 知識グラフ / ダイジェスト'],
    'exportCsv': ['导出表格数据', 'Export spreadsheet data', 'スプレッドシートを書き出し'],
    'syntaxTime': ['自然语言时间（如：明天 09:00、3天后 14点）', 'Natural dates (e.g. tomorrow 09:00, in 3 days)', '自然な日時表現（例：明日 09:00、3日後）'],
    'syntaxMeta': ['内联项目、标签与象限（支持全角 ＠＃！）', 'Inline project, tags & priority (@ # !1..4)', 'プロジェクト・タグ・優先度（全角 ＠＃！対応）'],
    'syntaxChecklist': ['首行标题 + 多行列表项自动生成清单', 'Title + bullet lines auto-builds a checklist', '見出し＋箇条書き行でチェックリストを自動生成'],
    'syntaxOperators': ['高级检索算子（支持全角冒号 ：）', 'Search operators (is:overdue / is:done / has:media)', '高度な検索演算子（全角コロン ： 対応）'],
    'uiZoom': ['缩放界面 / 恢复默认 100%', 'Zoom interface / Reset 100%', '表示倍率の変更 / 100%に戻す'],
    'openSettings': ['打开偏好设置', 'Open preferences', '設定を開く'],
    'showHelp': ['打开本快捷键说明', 'Show this shortcut guide', 'このショートカット一覧を表示'],
    'starterHint': ['试试一键插入智能语法：', 'Try one-tap smart syntax:', 'ワンタップでスマート入力を試す：'],
    'starterTimeLabel': ['明天 09:00', 'Tomorrow 09:00', '明日 09:00'],
    'starterTimeSnippet': ['明天 09:00 ', 'tomorrow 09:00 ', '明日 09:00 '],
    'starterProjectLabel': ['@项目 #标签', '@project #tag', '@プロジェクト #タグ'],
    'starterProjectSnippet': ['@工作 #待办 ', '@work #todo ', '@仕事 #タスク '],
    'starterPriorityLabel': ['!1 重要紧急', '!1 Urgent', '!1 最優先'],
    'starterPrioritySnippet': ['!1 ', '!1 ', '!1 '],
  };
  final entry = labels[key] ?? labels['title']!;
  return entry[switch (language) {
    'zh' => 0,
    'ja' => 2,
    _ => 1,
  }];
}
