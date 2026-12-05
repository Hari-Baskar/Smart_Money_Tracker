import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:smart_money_tracker/core/constants/app_colors.dart';
import 'package:smart_money_tracker/core/constants/app_sizes.dart';
import 'package:smart_money_tracker/core/theme/app_text_styles.dart';
import 'package:smart_money_tracker/core/constants/app_routes.dart';
import 'package:smart_money_tracker/core/common/widgets/category_icon_widget.dart';
import 'package:smart_money_tracker/core/models/transaction_model.dart';

class HistorySummaryCard extends StatelessWidget {
  final String selectedCategory;
  final String selectedSubcategory;
  final Set<String>? selectedCategories;
  final Set<String>? selectedSubcategories;
  final double totalSpent;
  final double totalIncome;
  final int incomeCount;
  final int expenseCount;
  final DateTimeRange? dateRange;
  final TransactionType? transactionType;
  final bool? isIncomeCategory;
  final String creditLabel;
  final String debitLabel;
  final VoidCallback? onAnalysisTap;
  final VoidCallback? onExportTap;
  final VoidCallback? onFilterTap;
  final int activeFiltersCount;

  const HistorySummaryCard({
    super.key,
    this.selectedCategory = 'All',
    this.selectedSubcategory = 'All',
    this.selectedCategories,
    this.selectedSubcategories,
    required this.totalSpent,
    required this.totalIncome,
    this.incomeCount = 0,
    this.expenseCount = 0,
    this.dateRange,
    this.transactionType,
    this.isIncomeCategory,
    this.creditLabel = 'Credits',
    this.debitLabel = 'Debits',
    this.onAnalysisTap,
    this.onExportTap,
    this.onFilterTap,
    this.activeFiltersCount = 0,
  });

  String _formatAmount(double val) {
    final isInt = val == val.truncateToDouble();
    return NumberFormat.currency(
      symbol: '₹',
      decimalDigits: isInt ? 0 : 2,
      locale: 'en_IN',
    ).format(val);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);

    String dateLabel = '';
    if (dateRange != null) {
      final start = DateFormat('MMM dd').format(dateRange!.start);
      final end = DateFormat('MMM dd, yyyy').format(dateRange!.end);
      dateLabel = '$start - $end';
    }

    final cats = selectedCategories ??
        (selectedCategory != 'All' ? {selectedCategory} : <String>{});
    final subs = selectedSubcategories ??
        (selectedSubcategory != 'All' ? {selectedSubcategory} : <String>{});

    final hasCustomCategory = cats.isNotEmpty;
    final hasCustomSubcategory = subs.isNotEmpty;

    String filterTitle;
    if (hasCustomCategory) {
      if (cats.length == 1) {
        final singleCat = cats.first;
        if (subs.length == 1) {
          final subRaw = subs.first;
          final subName =
              subRaw.contains(':') ? subRaw.split(':').last : subRaw;
          filterTitle = '$singleCat → $subName';
        } else if (subs.length > 1) {
          filterTitle = '$singleCat (${subs.length} subcategories)';
        } else {
          filterTitle = singleCat;
        }
      } else {
        if (subs.isNotEmpty) {
          filterTitle = '${cats.length} Categories, ${subs.length} Subs';
        } else {
          filterTitle = '${cats.length} Categories';
        }
      }
    } else if (hasCustomSubcategory) {
      if (subs.length == 1) {
        final subRaw = subs.first;
        final subName =
            subRaw.contains(':') ? subRaw.split(':').last : subRaw;
        filterTitle = 'Subcategory: $subName';
      } else {
        filterTitle = '${subs.length} Subcategories';
      }
    } else {
      filterTitle = 'All Transactions';
    }

    final totalTransactions = incomeCount + expenseCount;

    final isDebitOnly =
        transactionType == TransactionType.debit ||
        (isIncomeCategory == false) ||
        incomeCount == 0;
    final isCreditOnly =
        transactionType == TransactionType.credit ||
        (isIncomeCategory == true) ||
        expenseCount == 0;

    final creditValue = isDebitOnly ? '-' : _formatAmount(totalIncome);
    final creditColor = isDebitOnly
        ? AppColors.getTextMuted(context)
        : AppColors.success;
    final creditOnTap = isDebitOnly
        ? null
        : () {
            context.push(AppRoutes.income, extra: dateRange);
          };

    final debitValue = isCreditOnly ? '-' : _formatAmount(totalSpent);
    final debitColor = isCreditOnly
        ? AppColors.getTextMuted(context)
        : AppColors.getText(context);
    final debitOnTap = isCreditOnly
        ? null
        : () {
            context.push(AppRoutes.expense, extra: dateRange);
          };

    final dividerColor = AppColors.getDivider(context);
    final borderColor = AppColors.getBorder(context);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.getSurfaceContainerLowest(context),
        borderRadius: BorderRadius.circular(AppSizes.r8),
        border: isDark ? null : Border.all(color: borderColor, width: 1),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: AppColors.black.withValues(alpha: 0.03),
                  blurRadius: 14,
                  spreadRadius: 0,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Top Header Row (Filter details, Category Icon, Date & Arrow) ──
          InkWell(
            onTap: onFilterTap,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppSizes.r8),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppSizes.w16,
                vertical: AppSizes.h16,
              ),
              child: Row(
                children: [
                  // Icon indicator
                  Container(
                    width: AppSizes.r40,
                    height: AppSizes.r40,
                    decoration: BoxDecoration(
                      color: hasCustomCategory
                          ? (cats.length == 1
                              ? AppColors.getCategoryColor(cats.first)
                              : AppColors.primary)
                          : (isDark
                                ? AppColors.surfaceDark
                                : AppColors.primary.withValues(alpha: 0.12)),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: hasCustomCategory
                          ? (cats.length == 1
                              ? CategoryIconWidget(
                                  categoryName: cats.first,
                                  color: AppColors.white,
                                  size: AppSizes.r20,
                                )
                              : Icon(
                                  Icons.category_rounded,
                                  color: AppColors.white,
                                  size: AppSizes.r20,
                                ))
                          : (hasCustomSubcategory
                              ? Icon(
                                  Icons.subdirectory_arrow_right_rounded,
                                  color: isDark
                                      ? AppColors.white
                                      : AppColors.primary,
                                  size: AppSizes.r20,
                                )
                              : Icon(
                                  Icons.tune_rounded,
                                  color: isDark
                                      ? AppColors.white
                                      : AppColors.primary,
                                  size: AppSizes.r20,
                                )),
                    ),
                  ),
                  SizedBox(width: AppSizes.w12),
                  // Title and Subtitle
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          filterTitle,
                          style: AppTextStyles.subHeading(
                            context,
                            fontWeight: FontWeight.w600,
                            color: AppColors.getText(context),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        SizedBox(height: AppSizes.h2),
                        Text(
                          dateLabel.isNotEmpty
                              ? (activeFiltersCount > 0
                                    ? '$dateLabel · $activeFiltersCount filter${activeFiltersCount == 1 ? '' : 's'}'
                                    : dateLabel)
                              : 'Tap to filter history',
                          style: AppTextStyles.body(
                            context,
                            color: AppColors.getTextMuted(context),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: AppColors.getTextMuted(context),
                    size: AppSizes.r24,
                  ),
                ],
              ),
            ),
          ),

          Divider(
            height: 1,
            thickness: 1,
            indent: AppSizes.w16,
            endIndent: AppSizes.w16,
            color: dividerColor,
          ),

          // ── Metrics Row ──
          Row(
            children: [
              // 1. Credits
              Expanded(
                child: _buildMetricQuadrant(
                  context,
                  label: creditLabel,
                  value: creditValue,
                  valueColor: creditColor,
                  onTap: creditOnTap,
                  padding: EdgeInsets.fromLTRB(
                    AppSizes.w16,
                    AppSizes.h16,
                    AppSizes.w8,
                    AppSizes.h16,
                  ),
                ),
              ),
              // 2. Debits
              Expanded(
                child: _buildMetricQuadrant(
                  context,
                  label: debitLabel,
                  value: debitValue,
                  valueColor: debitColor,
                  onTap: debitOnTap,
                  padding: EdgeInsets.symmetric(
                    horizontal: AppSizes.w8,
                    vertical: AppSizes.h16,
                  ),
                ),
              ),
              // 3. Total Transactions
              Expanded(
                child: _buildMetricQuadrant(
                  context,
                  label: 'Transactions',
                  shortLabel: 'Txn',
                  value: '$totalTransactions',
                  valueColor: AppColors.getText(context),
                  padding: EdgeInsets.fromLTRB(
                    AppSizes.w8,
                    AppSizes.h16,
                    AppSizes.w16,
                    AppSizes.h16,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricQuadrant(
    BuildContext context, {
    required String label,
    String? shortLabel,
    required String value,
    Color? valueColor,
    VoidCallback? onTap,
    required EdgeInsetsGeometry padding,
  }) {
    final labelColor = AppColors.getTextMuted(context);
    final labelStyle = AppTextStyles.body(context, color: labelColor);

    Widget buildLabel(BoxConstraints constraints) {
      if (shortLabel == null) {
        return Text(
          label,
          style: labelStyle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      }

      final textPainter = TextPainter(
        text: TextSpan(text: label, style: labelStyle),
        maxLines: 1,
        textDirection: Directionality.of(context),
      )..layout(maxWidth: double.infinity);

      final displayLabel =
          textPainter.width <= constraints.maxWidth ? label : shortLabel;

      return Text(
        displayLabel,
        style: labelStyle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    final content = Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          LayoutBuilder(
            builder: (context, constraints) => buildLabel(constraints),
          ),
          SizedBox(height: AppSizes.h4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: AppTextStyles.subHeading(
                context,
                fontWeight: FontWeight.w700,
                color: valueColor ?? AppColors.getText(context),
              ).copyWith(letterSpacing: -0.3),
            ),
          ),
        ],
      ),
    );

    if (onTap != null) {
      return InkWell(onTap: onTap, child: content);
    }
    return content;
  }
}
