/// Localized strings for recurring series folding, project quick filters, and
/// batch reminder lead-time adjustments in AI extraction preview.
const Map<String, Map<String, String>> workspacePlanStrings = {
  'en': {
    'collapseRecurringSeries': 'Compact repeats',
    'collapseRecurringSeriesCount': 'Compact repeats (-{count})',
    'expandRecurringSeriesCount': '{count} repeats folded · Show all',
    'seriesMoreOccurrences': '+{count} upcoming',
    'allProjectsFilter': 'All projects',
    'captureBatchLeadLabel': 'Batch reminder lead',
    'captureLeadAtTime': 'At time',
    'captureLeadMinutes': '{min}m early',
    'captureBatchLeadApplied': 'Updated reminder lead for {count} tasks',
  },
  'zh': {
    'collapseRecurringSeries': '精简重复日程',
    'collapseRecurringSeriesCount': '精简重复日程（合并 {count} 项）',
    'expandRecurringSeriesCount': '已合并 {count} 项重复 · 展开全部',
    'seriesMoreOccurrences': '+{count} 场后续',
    'allProjectsFilter': '全部项目',
    'captureBatchLeadLabel': '批量提前提醒',
    'captureLeadAtTime': '准点',
    'captureLeadMinutes': '提前 {min} 分',
    'captureBatchLeadApplied': '已批量更新 {count} 项的提醒提前量',
  },
  'ja': {
    'collapseRecurringSeries': '繰り返しを要約',
    'collapseRecurringSeriesCount': '繰り返しを要約（-{count}件）',
    'expandRecurringSeriesCount': '{count}件の繰り返しを省略中 · すべて表示',
    'seriesMoreOccurrences': '他 +{count} 回',
    'allProjectsFilter': 'すべてのプロジェクト',
    'captureBatchLeadLabel': '一括事前通知',
    'captureLeadAtTime': '開始時',
    'captureLeadMinutes': '{min}分前',
    'captureBatchLeadApplied': '{count}件の事前通知を一括更新しました',
  },
};
