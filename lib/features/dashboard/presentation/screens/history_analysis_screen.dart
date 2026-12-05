import 'package:flutter/material.dart';
import 'package:smart_money_tracker/core/constants/app_colors.dart';
import 'package:smart_money_tracker/core/theme/app_text_styles.dart';
import 'package:smart_money_tracker/core/models/transaction_model.dart';
import 'package:smart_money_tracker/features/dashboard/presentation/widgets/history_analysis_view.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:smart_money_tracker/core/constants/app_sizes.dart';

class HistoryAnalysisScreen extends HookConsumerWidget {
  final List<TransactionModel> transactions;
  final DateTimeRange dateRange;
  final String title;

  const HistoryAnalysisScreen({
    super.key,
    required this.transactions,
    required this.dateRange,
    this.title = 'Analysis',
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.background,
      appBar: AppBar(
        backgroundColor: AppColors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          title,
          style: AppTextStyles.subHeading(
            context,
          ).copyWith(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.only(
          left: AppSizes.w16,
          right: AppSizes.w16,
          top: AppSizes.w16,
          bottom: AppSizes.h(100),
        ),
        child: HistoryAnalysisView(
          transactions: transactions,
          dateRange: dateRange,
        ),
      ),
    );
  }
}
