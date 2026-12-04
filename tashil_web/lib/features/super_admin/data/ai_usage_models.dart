/// Super Admin "AI usage" payload (`GET /api/v1/admin/ai-usage`). Every figure
/// is computed by the backend; the client only formats and plots them.
class AiUsageSummary {
  const AiUsageSummary({
    required this.month,
    required this.isCurrentMonth,
    required this.truncated,
    required this.spend,
    required this.questions,
    required this.tokens,
    required this.pricing,
    required this.byTenant,
    required this.byDay,
    required this.byModel,
    required this.byOutcome,
    required this.recent,
  });

  final String month;
  final bool isCurrentMonth;
  final bool truncated;
  final AiUsageSpend spend;
  final AiUsageQuestions questions;
  final AiUsageTokens tokens;
  final AiUsagePricing pricing;
  final List<AiUsageBucket> byTenant;
  final List<AiUsageBucket> byDay;
  final List<AiUsageBucket> byModel;
  final Map<String, int> byOutcome;
  final List<AiUsageRecent> recent;

  factory AiUsageSummary.fromJson(Map<String, dynamic> j) => AiUsageSummary(
        month: _s(j['month']),
        isCurrentMonth: j['is_current_month'] == true,
        truncated: j['truncated'] == true,
        spend: AiUsageSpend.fromJson(_m(j['spend'])),
        questions: AiUsageQuestions.fromJson(_m(j['questions'])),
        tokens: AiUsageTokens.fromJson(_m(j['tokens'])),
        pricing: AiUsagePricing.fromJson(_m(j['pricing'])),
        byTenant: _list(j['by_tenant'], AiUsageBucket.fromJson),
        byDay: _list(j['by_day'], AiUsageBucket.fromJson),
        byModel: _list(j['by_model'], AiUsageBucket.fromJson),
        byOutcome: {
          for (final e in _m(j['by_outcome']).entries) e.key: _i(e.value),
        },
        recent: _list(j['recent'], AiUsageRecent.fromJson),
      );
}

class AiUsageSpend {
  const AiUsageSpend({
    required this.monthSpendUsd,
    required this.ledgerAvailable,
    required this.loggedSpendUsd,
    required this.monthlyCreditUsd,
    required this.creditRemainingUsd,
    required this.creditUsedPct,
    required this.switchBudgetUsd,
    required this.switchBudgetRemainingUsd,
    required this.switchedToGemini,
  });

  final double monthSpendUsd;
  final bool ledgerAvailable;
  final double loggedSpendUsd;
  final double monthlyCreditUsd;
  final double creditRemainingUsd;
  final double creditUsedPct;
  final double switchBudgetUsd;
  final double switchBudgetRemainingUsd;
  final bool switchedToGemini;

  factory AiUsageSpend.fromJson(Map<String, dynamic> j) => AiUsageSpend(
        monthSpendUsd: _d(j['month_spend_usd']),
        ledgerAvailable: j['ledger_available'] == true,
        loggedSpendUsd: _d(j['logged_spend_usd']),
        monthlyCreditUsd: _d(j['monthly_credit_usd']),
        creditRemainingUsd: _d(j['credit_remaining_usd']),
        creditUsedPct: _d(j['credit_used_pct']),
        switchBudgetUsd: _d(j['switch_budget_usd']),
        switchBudgetRemainingUsd: _d(j['switch_budget_remaining_usd']),
        switchedToGemini: j['switched_to_gemini'] == true,
      );
}

class AiUsageQuestions {
  const AiUsageQuestions({
    required this.month,
    required this.today,
    required this.aiQuestions,
    required this.avgCostUsd,
  });

  final int month;
  final int today;
  final int aiQuestions;
  final double avgCostUsd;

  factory AiUsageQuestions.fromJson(Map<String, dynamic> j) => AiUsageQuestions(
        month: _i(j['month']),
        today: _i(j['today']),
        aiQuestions: _i(j['ai_questions']),
        avgCostUsd: _d(j['avg_cost_usd']),
      );
}

class AiUsageTokens {
  const AiUsageTokens({
    required this.input,
    required this.output,
    required this.aiCalls,
  });

  final int input;
  final int output;
  final int aiCalls;

  factory AiUsageTokens.fromJson(Map<String, dynamic> j) => AiUsageTokens(
        input: _i(j['input']),
        output: _i(j['output']),
        aiCalls: _i(j['ai_calls']),
      );
}

class AiUsagePricing {
  const AiUsagePricing({
    required this.provider,
    required this.model,
    required this.inputUsdPerMTok,
    required this.outputUsdPerMTok,
    this.sourceUrl = '',
  });

  final String provider;
  final String model;
  final double inputUsdPerMTok;
  final double outputUsdPerMTok;

  /// Where the backend's rates come from (empty when not configured).
  final String sourceUrl;

  factory AiUsagePricing.fromJson(Map<String, dynamic> j) => AiUsagePricing(
        provider: _s(j['provider']),
        model: _s(j['model']),
        inputUsdPerMTok: _d(j['input_usd_per_mtok']),
        outputUsdPerMTok: _d(j['output_usd_per_mtok']),
        sourceUrl: _s(j['source_url']),
      );
}

/// One aggregation row: a company, a day (`key` = YYYY-MM-DD) or a model.
class AiUsageBucket {
  const AiUsageBucket({
    required this.key,
    required this.provider,
    required this.model,
    required this.questions,
    required this.aiCalls,
    required this.inputTokens,
    required this.outputTokens,
    required this.costUsd,
  });

  final String key;
  final String provider;
  final String model;
  final int questions;
  final int aiCalls;
  final int inputTokens;
  final int outputTokens;
  final double costUsd;

  factory AiUsageBucket.fromJson(Map<String, dynamic> j) => AiUsageBucket(
        key: _s(j['key']),
        provider: _s(j['provider']),
        model: _s(j['model']),
        questions: _i(j['questions']),
        aiCalls: _i(j['ai_calls']),
        inputTokens: _i(j['input_tokens']),
        outputTokens: _i(j['output_tokens']),
        costUsd: _d(j['cost_usd']),
      );
}

class AiUsageRecent {
  const AiUsageRecent({
    required this.createdAt,
    required this.tenantId,
    required this.userId,
    required this.provider,
    required this.model,
    required this.aiCalls,
    required this.inputTokens,
    required this.outputTokens,
    required this.costUsd,
    required this.outcome,
    required this.status,
    required this.durationMs,
    required this.reportId,
    required this.questionPreview,
  });

  final DateTime createdAt;
  final String tenantId;
  final String userId;
  final String provider;
  final String model;
  final int aiCalls;
  final int inputTokens;
  final int outputTokens;
  final double costUsd;
  final String outcome;
  final String status;
  final int durationMs;
  final String reportId;
  final String questionPreview;

  factory AiUsageRecent.fromJson(Map<String, dynamic> j) => AiUsageRecent(
        createdAt: DateTime.tryParse(_s(j['created_at']))?.toUtc() ??
            DateTime.utc(1970),
        tenantId: _s(j['tenant_id']),
        userId: _s(j['user_id']),
        provider: _s(j['provider']),
        model: _s(j['model']),
        aiCalls: _i(j['ai_calls']),
        inputTokens: _i(j['input_tokens']),
        outputTokens: _i(j['output_tokens']),
        costUsd: _d(j['cost_usd']),
        outcome: _s(j['outcome']),
        status: _s(j['status']),
        durationMs: _i(j['duration_ms']),
        reportId: _s(j['report_id']),
        questionPreview: _s(j['question_preview']),
      );
}

String _s(Object? v) => v == null ? '' : '$v';
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
Map<String, dynamic> _m(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) f) => v is List
    ? [
        for (final e in v)
          if (e is Map) f(Map<String, dynamic>.from(e))
      ]
    : <T>[];
