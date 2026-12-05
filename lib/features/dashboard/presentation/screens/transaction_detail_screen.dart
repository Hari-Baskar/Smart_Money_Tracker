import 'package:smart_money_tracker/core/constants/app_sizes.dart';
import 'package:smart_money_tracker/core/constants/app_colors.dart';
import 'package:smart_money_tracker/core/theme/app_text_styles.dart';
import 'package:smart_money_tracker/core/models/transaction_model.dart';
import 'package:smart_money_tracker/core/services/analytics_service.dart';
import 'package:smart_money_tracker/core/models/app_config_model.dart';
import 'package:smart_money_tracker/core/common/widgets/category_icon_widget.dart';
import 'package:smart_money_tracker/core/common/widgets/delete_transaction_dialog.dart';
import 'package:smart_money_tracker/core/common/widgets/delete_transaction_bottom_sheet.dart';
import 'package:smart_money_tracker/core/common/widgets/app_text_field.dart';
import 'package:smart_money_tracker/features/auth/presentation/providers/auth_provider.dart';
import 'package:smart_money_tracker/features/dashboard/presentation/providers/transaction_provider.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:smart_money_tracker/core/utils/app_toast.dart';
import 'package:smart_money_tracker/core/models/ignored_transaction_model.dart';
import 'package:smart_money_tracker/features/dashboard/presentation/screens/ignored_transactions_screen.dart';
import 'package:intl/intl.dart';

import '../providers/subcategory_provider.dart';

import '../widgets/bank_picker_widget.dart';
import '../widgets/payment_method_picker_widget.dart';
import '../widgets/split_summary_widget.dart';
import '../widgets/split_item_widget.dart';
import '../widgets/txn_category_picker_sheet.dart';
import '../widgets/txn_subcategory_picker_sheet.dart';
import 'package:smart_money_tracker/core/common/widgets/primary_button.dart';
import 'package:smart_money_tracker/core/constants/app_toast_messages.dart';

class TransactionDetailScreen extends HookConsumerWidget {
  final TransactionModel transaction;
  final bool isIgnored;
  const TransactionDetailScreen({
    super.key,
    required this.transaction,
    this.isIgnored = false,
  });

  static const List<String> _expenseCategories = [
    'Bills',
    'Entertainment',
    'Food',
    'Health',
    'Investment',
    'Other',
    'Shopping',
    'Travel',
  ];

  static const List<String> _incomeCategories = ['Salary', 'Other'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final merchantController = useTextEditingController(
      text: transaction.merchant,
    );
    final amountController = useTextEditingController(
      text: transaction.amount.toStringAsFixed(2),
    );
    final selectedDate = useState(transaction.date);
    final selectedCategory = useState(transaction.category);
    final selectedSubcategory = useState(transaction.subcategory);
    final selectedType = useState(transaction.type);
    final splits = useState<List<TransactionSplit>>(
      List.from(transaction.splits),
    );
    final splitControllers = useState<List<TextEditingController>>([]);
    final isSaving = useState(false);
    final isMounted = useIsMounted();

    final initialBankId = useMemoized(() => transaction.bankId);
    final initialCustomBank = useMemoized(() => '');

    final initialPaymentId = useMemoized(() => transaction.paymentMethodId);
    final initialCustomPayment = useMemoized(() => '');

    final selectedBankId = useState<String?>(initialBankId);
    final customBankController = useTextEditingController(
      text: initialCustomBank,
    );

    final selectedPaymentMethodId = useState<String?>(initialPaymentId);
    final customPaymentController = useTextEditingController(
      text: initialCustomPayment,
    );

    // Register rebuild triggers for custom bank and payment method changes
    final _ = selectedBankId.value;
    final __ = selectedPaymentMethodId.value;

    useEffect(() {
      splitControllers.value = transaction.splits
          .map(
            (s) => TextEditingController(
              text: s.amount > 0 ? s.amount.toString() : '',
            ),
          )
          .toList();
      return () {
        for (var controller in splitControllers.value) {
          controller.dispose();
        }
      };
    }, [transaction.id]);

    Future<void> selectDateTime(
      DateTime initialDate,
      Function(DateTime) onPicked,
    ) async {
      final DateTime? pickedDate = await showDatePicker(
        context: context,
        initialDate: initialDate,
        firstDate: DateTime(2000),
        lastDate: DateTime.now(),
        builder: (context, child) {
          final isDark = AppColors.isDark(context);
          return Theme(
            data: Theme.of(context).copyWith(
              colorScheme: isDark
                  ? const ColorScheme.dark(
                      primary: AppColors.primaryContainer,
                      onPrimary: AppColors.white,
                      primaryContainer: AppColors.primary,
                      onPrimaryContainer: AppColors.white,
                      surface: AppColors.surfaceDark,
                      onSurface: AppColors.white,
                    )
                  : const ColorScheme.light(
                      primary: AppColors.primary,
                      onPrimary: AppColors.white,
                      onSurface: AppColors.textLight,
                    ),
            ),
            child: child!,
          );
        },
      );

      if (pickedDate != null) {
        if (!isMounted()) return;
        final TimeOfDay? pickedTime = await showTimePicker(
          context: context,
          initialTime: TimeOfDay.fromDateTime(initialDate),
          builder: (context, child) {
            final isDark = AppColors.isDark(context);
            return Theme(
              data: Theme.of(context).copyWith(
                colorScheme: isDark
                    ? const ColorScheme.dark(
                        primary: AppColors.primaryContainer,
                        onPrimary: AppColors.white,
                        primaryContainer: AppColors.primary,
                        onPrimaryContainer: AppColors.white,
                        surface: AppColors.surfaceDark,
                        onSurface: AppColors.white,
                      )
                    : const ColorScheme.light(
                        primary: AppColors.primary,
                        onPrimary: AppColors.white,
                        onSurface: AppColors.textLight,
                      ),
              ),
              child: child!,
            );
          },
        );

        if (pickedTime != null) {
          onPicked(
            DateTime(
              pickedDate.year,
              pickedDate.month,
              pickedDate.day,
              pickedTime.hour,
              pickedTime.minute,
            ),
          );
        }
      }
    }

    final manuallyEditedIndices = useState<Set<int>>({});

    void addSplit() {
      final totalAmount = double.tryParse(amountController.text) ?? 0.0;
      if (splits.value.isEmpty) {
        final half1 = double.parse((totalAmount / 2).toStringAsFixed(2));
        final half2 = double.parse((totalAmount - half1).toStringAsFixed(2));

        final cat1 = selectedCategory.value.isNotEmpty ? selectedCategory.value : 'Food';
        final sub1 = selectedSubcategory.value.isNotEmpty ? selectedSubcategory.value : 'General';

        final split1 = TransactionSplit(
          amount: half1,
          category: cat1,
          subcategory: sub1,
          date: selectedDate.value,
        );
        final split2 = TransactionSplit(
          amount: half2,
          category: 'Other',
          subcategory: 'General',
          date: selectedDate.value,
        );

        String formatAmt(double a) =>
            a > 0 ? (a % 1 == 0 ? a.toInt().toString() : a.toStringAsFixed(2)) : '';

        final ctrl1 = TextEditingController(text: formatAmt(half1));
        final ctrl2 = TextEditingController(text: formatAmt(half2));

        splits.value = [split1, split2];
        splitControllers.value = [ctrl1, ctrl2];
        manuallyEditedIndices.value = {};
      } else {
        final currentSum = splits.value.fold(0.0, (sum, s) => sum + s.amount);
        final remaining = (totalAmount - currentSum) > 0 ? (totalAmount - currentSum) : 0.0;
        final remFormatted = double.parse(remaining.toStringAsFixed(2));

        final newSplit = TransactionSplit(
          amount: remFormatted,
          category: 'Other',
          subcategory: 'General',
          date: selectedDate.value,
        );

        String formatAmt(double a) =>
            a > 0 ? (a % 1 == 0 ? a.toInt().toString() : a.toStringAsFixed(2)) : '';

        final newCtrl = TextEditingController(text: formatAmt(remFormatted));

        splits.value = [...splits.value, newSplit];
        splitControllers.value = [...splitControllers.value, newCtrl];
      }
    }

    void onSplitAmountChanged(int index, double newAmount) {
      final totalAmount = double.tryParse(amountController.text) ?? 0.0;
      final newEdited = Set<int>.from(manuallyEditedIndices.value)..add(index);
      manuallyEditedIndices.value = newEdited;

      final updatedList = List<TransactionSplit>.from(splits.value);
      updatedList[index] = TransactionSplit(
        amount: newAmount,
        category: updatedList[index].category,
        subcategory: updatedList[index].subcategory,
        notes: updatedList[index].notes,
        date: updatedList[index].date,
      );

      final uneditedIndices = <int>[];
      for (int i = 0; i < updatedList.length; i++) {
        if (i != index && !newEdited.contains(i)) {
          uneditedIndices.add(i);
        }
      }

      int? targetIndex;
      if (uneditedIndices.isNotEmpty) {
        targetIndex = uneditedIndices.last;
      } else if (updatedList.length == 2) {
        targetIndex = index == 0 ? 1 : 0;
      }

      if (targetIndex != null) {
        double otherSum = 0.0;
        for (int i = 0; i < updatedList.length; i++) {
          if (i != targetIndex) {
            otherSum += updatedList[i].amount;
          }
        }
        final rem = totalAmount - otherSum;
        final balancedAmount = rem > 0 ? double.parse(rem.toStringAsFixed(2)) : 0.0;

        updatedList[targetIndex] = TransactionSplit(
          amount: balancedAmount,
          category: updatedList[targetIndex].category,
          subcategory: updatedList[targetIndex].subcategory,
          notes: updatedList[targetIndex].notes,
          date: updatedList[targetIndex].date,
        );

        final text = balancedAmount > 0
            ? (balancedAmount % 1 == 0
                ? balancedAmount.toInt().toString()
                : balancedAmount.toStringAsFixed(2))
            : '';
        if (splitControllers.value.length > targetIndex) {
          splitControllers.value[targetIndex].text = text;
        }
      }

      splits.value = updatedList;
    }

    void removeSplit(int index) {
      final newList = List<TransactionSplit>.from(splits.value);
      newList.removeAt(index);
      splits.value = newList;

      final newControllers =
          List<TextEditingController>.from(splitControllers.value);
      newControllers[index].dispose();
      newControllers.removeAt(index);
      splitControllers.value = newControllers;

      final newEdited = <int>{};
      for (final i in manuallyEditedIndices.value) {
        if (i < index) {
          newEdited.add(i);
        } else if (i > index) {
          newEdited.add(i - 1);
        }
      }
      manuallyEditedIndices.value = newEdited;
    }

    Future<void> saveChanges() async {
      isSaving.value = true;
      try {
        final amountText = amountController.text;
        if (amountText.isEmpty || double.tryParse(amountText) == null) {
          AppToast.show(context, 'Please enter a valid amount', isError: true);
          isSaving.value = false;
          return;
        }

        final authState = ref.read(authStateProvider);
        final userId = authState.value?.id;
        if (userId == null) return;

        final totalAmount = double.tryParse(amountController.text) ?? 0.0;
        final totalSplit = splits.value.fold(
          0.0,
          (sum, item) => sum + item.amount,
        );

        if (totalSplit > totalAmount + 0.01) {
          AppToast.show(
            context,
            AppToastMessages.splitExceedsTotal,
            isError: true,
          );
          isSaving.value = false;
          return;
        }

        final repository = ref.read(transactionRepositoryProvider);

        String getMappedCategoryId(String catName) =>
            catName.isNotEmpty ? catName : 'Other';
        String getMappedSubcategoryId(String catName, String subName) =>
            subName.isNotEmpty ? subName : 'General';

        final mappedCategoryId = getMappedCategoryId(selectedCategory.value);
        final mappedSubcategoryId = getMappedSubcategoryId(
          selectedCategory.value,
          selectedSubcategory.value,
        );

        final finalBankId = selectedBankId.value;
        final finalPaymentMethodId = selectedPaymentMethodId.value;

        final resolvedSplits = splits.value
            .where((split) => split.amount > 0)
            .map(
              (split) => TransactionSplit(
                amount: split.amount,
                category: getMappedCategoryId(split.category),
                subcategory: getMappedSubcategoryId(
                  split.category,
                  split.subcategory,
                ),
                notes: split.notes,
                date: split.date ?? selectedDate.value,
              ),
            )
            .toList();

        final splitSubcategories = resolvedSplits
            .map((s) => '${s.category}-${s.subcategory}')
            .toList();

        // Only include base subcategory in duplicate check if an unallocated remainder exists
        if ((totalAmount - totalSplit) > 0.01) {
          splitSubcategories.add('$mappedCategoryId-$mappedSubcategoryId');
        }

        if (splitSubcategories.toSet().length < splitSubcategories.length) {
          AppToast.show(
            context,
            'Splits must have different subcategories',
            isError: true,
          );
          isSaving.value = false;
          return;
        }

        final updatedTransaction = transaction.copyWith(
          merchant: merchantController.text,
          amount: totalAmount,
          date: selectedDate.value,
          category: mappedCategoryId,
          subcategory: mappedSubcategoryId,
          type: selectedType.value,
          splits: resolvedSplits,
          isEdited: true,
          bankId: finalBankId?.isEmpty == true ? null : finalBankId,
          paymentMethodId: finalPaymentMethodId?.isEmpty == true
              ? null
              : finalPaymentMethodId,
        );
        await repository.saveTransaction(userId, updatedTransaction);

        if (isMounted()) {
          AppToast.show(context, 'Transaction Updated');
          Navigator.pop(context);
        }
      } catch (e) {
        debugPrint('Error saving transaction in TransactionDetailScreen: $e');
        if (isMounted()) {
          AppToast.show(context, AppToastMessages.error, isError: true);
        }
      } finally {
        if (isMounted()) isSaving.value = false;
      }
    }

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.background,
      appBar: AppBar(
        backgroundColor: AppColors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.close_rounded,
            color: Theme.of(context).colorScheme.onBackground,
            size: 24.r,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        centerTitle: true,
        title: Text(
          isIgnored ? 'Transaction' : 'Edit Transaction',
          style: AppTextStyles.subHeading(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(AppSizes.w12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: isIgnored
                  ? () {
                      AppToast.show(
                        context,
                        AppToastMessages.editIgnoredError,
                        isError: true,
                      );
                    }
                  : null,
              child: AbsorbPointer(
                absorbing: isIgnored,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: AppSizes.h16),

                    _buildSectionTitle(context, 'General Info'),
                    _buildInfoCard(context, [
                      _buildEditField(
                        context,
                        'Amount',
                        amountController,
                        Icons.currency_rupee_rounded,
                        hint: '0.00',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      _buildTypePicker(
                        context,
                        selectedType,
                        selectedCategory,
                        selectedSubcategory,
                      ),
                      _buildEditField(
                        context,
                        'Merchant',
                        merchantController,
                        Icons.storefront_rounded,
                      ),
                      if (splits.value.isEmpty) ...[
                        _buildCategoryPicker(
                          context,
                          ref,
                          selectedCategory,
                          selectedSubcategory,
                          selectedType,
                        ),
                        _buildSubcategoryPicker(
                          context,
                          ref,
                          selectedCategory,
                          selectedSubcategory,
                          selectedType,
                        ),
                      ],
                      _buildBankPicker(
                        context,
                        selectedBankId,
                        customBankController,
                      ),
                      _buildPaymentMethodPicker(
                        context,
                        selectedPaymentMethodId,
                        customPaymentController,
                      ),
                      _buildDateField(context, selectedDate, selectDateTime),
                    ]),

                    SizedBox(height: AppSizes.h32),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _buildSectionTitle(context, 'Split Transaction'),
                        IconButton(
                          onPressed: addSplit,
                          icon: Icon(
                            Icons.add_circle_outline_rounded,
                            size: AppSizes.r24,
                          ),
                        ),
                      ],
                    ),

                    if (splits.value.isEmpty)
                      Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: AppSizes.h8,
                          horizontal: AppSizes.w16,
                        ),
                        child: Text(
                          'No splits added. Tap the + icon to split this expense.',
                          style: AppTextStyles.small(
                            context,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else ...[
                      ...splits.value.asMap().entries.map(
                        (entry) => SplitItemWidget(
                          index: entry.key,
                          split: entry.value,
                          splits: splits,
                          splitControllers: splitControllers,
                          selectDateTime: selectDateTime,
                          isIncome:
                              selectedType.value == TransactionType.credit,
                          expenseCategories: _expenseCategories,
                          incomeCategories: _incomeCategories,
                          onAmountChanged: onSplitAmountChanged,
                          onRemove: () => removeSplit(entry.key),
                        ),
                      ),
                      Center(
                        child: TextButton.icon(
                          onPressed: addSplit,
                          icon: Icon(
                            Icons.add_rounded,
                            size: AppSizes.r20,
                            color: AppColors.getTextMuted(context),
                          ),
                          label: Text(
                            'Add Another Split',
                            style: AppTextStyles.body(
                              context,
                              color: AppColors.getTextMuted(context),
                            ).copyWith(fontWeight: FontWeight.w600),
                          ),
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.symmetric(
                              horizontal: AppSizes.w16,
                              vertical: AppSizes.h8,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: AppSizes.h12),
                      _buildSplitSummary(context, splits, amountController),
                    ],

                    SizedBox(height: AppSizes.h16),
                    _buildSectionTitle(context, 'Original SMS'),
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.all(AppSizes.r16),
                      decoration: BoxDecoration(
                        color: AppColors.getSurfaceContainerLowest(context),
                        borderRadius: AppSizes.cardBorderRadius,
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.isDark(context)
                                ? AppColors.black.withOpacity(0.2)
                                : AppColors.black.withOpacity(0.04),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                        border: Border.all(
                          color: AppColors.isDark(context)
                              ? AppColors.white.withOpacity(0.05)
                              : AppColors.black.withOpacity(0.03),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        transaction.rawSms,
                        style: AppTextStyles.body(
                          context,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            SizedBox(height: AppSizes.h40),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSizes.w16,
            AppSizes.h12,
            AppSizes.w16,
            AppSizes.h16,
          ),
          child: !isIgnored
              ? Row(
                  children: [
                    PrimaryButton(
                      text: 'Delete',
                      isOutlined: true,
                      foregroundColor: AppColors.error,
                      isExpanded: false,
                      onPressed: () async {
                        final shouldDelete =
                            await showDeleteTransactionBottomSheet(context);

                        if (shouldDelete == true) {
                          await ref
                              .read(transactionSyncProvider.notifier)
                              .deleteTransaction(transaction.id);
                          if (context.mounted) {
                            Navigator.pop(context);
                            AppToast.show(
                              context,
                              'Your transaction moved to the Manage transaction',
                            );
                          }
                        }
                      },
                    ),
                    SizedBox(width: AppSizes.w8),
                    Expanded(
                      child: PrimaryButton(
                        text: 'Save Transaction',
                        onPressed: saveChanges,
                        isLoading: isSaving.value,
                        isExpanded: true,
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    PrimaryButton(
                      text: 'Delete',
                      isOutlined: true,
                      foregroundColor: AppColors.error,
                      isExpanded: false,
                      onPressed: () async {
                        final shouldDelete =
                            await showDeleteTransactionBottomSheet(
                              context,
                              isPermanent: true,
                            );
                        if (shouldDelete == true) {
                          final ignored = IgnoredTransactionModel(
                            id: transaction.id,
                            rawSms: transaction.rawSms,
                            date: transaction.date,
                            amount: transaction.amount,
                            merchant: transaction.merchant,
                          );
                          await ref
                              .read(ignoredTransactionsProvider.notifier)
                              .deletePermanently(ignored);
                          if (context.mounted) {
                            Navigator.pop(context);
                            AppToast.show(context, AppToastMessages.deleted);
                          }
                        }
                      },
                    ),
                    SizedBox(width: AppSizes.w8),
                    Expanded(
                      child: PrimaryButton(
                        text: 'Restore Transaction',
                        isLoading: isSaving.value,
                        isExpanded: true,
                        onPressed: () async {
                          isSaving.value = true;
                          try {
                            final userId = ref
                                .read(authStateProvider)
                                .value
                                ?.id;
                            if (userId != null) {
                              await ref
                                  .read(transactionRepositoryProvider)
                                  .restoreIgnoredTransaction(
                                    userId,
                                    transaction.id,
                                  );
                              await ref
                                  .read(transactionRepositoryProvider)
                                  .saveTransaction(userId, transaction);
                              if (context.mounted) {
                                Navigator.pop(context);
                                AppToast.show(
                                  context,
                                  AppToastMessages.restored,
                                );
                              }
                            }
                          } finally {
                            if (isMounted()) isSaving.value = false;
                          }
                        },
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(BuildContext context, String title) {
    return Padding(
      padding: EdgeInsets.only(bottom: AppSizes.h12, left: AppSizes.w4),
      child: Text(
        title,
        style: AppTextStyles.body(
          context,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildInfoCard(BuildContext context, List<Widget> children) {
    return Column(children: children);
  }

  Widget _buildEditField(
    BuildContext context,
    String label,
    TextEditingController controller,
    IconData icon, {
    String hint = '',
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: AppSizes.h12),
      child: Row(
        children: [
          Container(
            width: AppSizes.r(36),
            height: AppSizes.r(36),
            decoration: const BoxDecoration(
              color: Colors.orange,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: AppSizes.r20),
          ),
          SizedBox(width: AppSizes.w16),
          Expanded(
            child: AppTextField(
              controller: controller,
              keyboardType: keyboardType,
              labelText: label,
              hintText: hint.isNotEmpty ? hint : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryPicker(
    BuildContext context,
    WidgetRef ref,
    ValueNotifier<String> selectedCategory,
    ValueNotifier<String> selectedSubcategory,
    ValueNotifier<TransactionType> selectedType,
  ) {
    final categoriesAsync = ref.watch(categoriesProvider);

    return categoriesAsync.when(
      data: (categories) {
        final isIncome = selectedType.value == TransactionType.credit;
        final cat = categories.firstWhere(
          (c) => c.id == selectedCategory.value,
          orElse: () => CategoryModel(
            id: selectedCategory.value,
            name:
                selectedCategory.value.isEmpty ||
                    selectedCategory.value.toLowerCase() == 'unknown'
                ? 'Other'
                : selectedCategory.value,
          ),
        );
        final displayCategoryText = cat.isArchived
            ? '${cat.name} (Archived)'
            : cat.name;
        final displayCategoryRaw = cat.name;

        final catColor = AppColors.getCategoryColor(displayCategoryRaw);
        final catBg = AppColors.getCategoryBgColor(context, displayCategoryRaw);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => showModalBottomSheet(
            context: context,
            backgroundColor: AppColors.transparent,
            isScrollControlled: true,
            builder: (context) => TxnCategoryPickerSheet(
              selectedCategory: selectedCategory,
              selectedSubcategory: selectedSubcategory,
              isIncome: isIncome,
            ),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: AppSizes.h12),
            child: Row(
              children: [
                Container(
                  width: AppSizes.r(36),
                  height: AppSizes.r(36),
                  decoration: BoxDecoration(
                    color: catColor,
                    shape: BoxShape.circle,
                  ),
                  child: CategoryIconWidget(
                    categoryName: displayCategoryRaw,
                    emoji: cat.emoji,
                    color: Colors.white,
                    size: AppSizes.r20,
                  ),
                ),
                SizedBox(width: AppSizes.w16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Category',
                        style: AppTextStyles.body(
                          context,
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurfaceVariant.withOpacity(0.7),
                        ),
                      ),
                      SizedBox(height: AppSizes.h(2)),
                      Text(
                        displayCategoryText.length > 13
                            ? '${displayCategoryText.substring(0, 11)}...'
                            : displayCategoryText,
                        style: AppTextStyles.body(context),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.keyboard_arrow_right_rounded,
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurfaceVariant.withOpacity(0.5),
                  size: AppSizes.r20,
                ),
              ],
            ),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
    );
  }

  Widget _buildSubcategoryPicker(
    BuildContext context,
    WidgetRef ref,
    ValueNotifier<String> selectedCategory,
    ValueNotifier<String> selectedSubcategory,
    ValueNotifier<TransactionType> selectedType,
  ) {
    final subcategoriesAsync = ref.watch(subcategoriesProvider);

    return subcategoriesAsync.when(
      data: (allSubs) {
        final isIncome = selectedType.value == TransactionType.credit;
        final filteredSubs = allSubs
            .where(
              (s) =>
                  s.parentCategoryId == selectedCategory.value &&
                  s.isIncome == isIncome,
            )
            .toList();

        final subcat = allSubs.firstWhere(
          (s) => s.id == selectedSubcategory.value,
          orElse: () => SubcategoryModel(
            id: selectedSubcategory.value,
            name: 'General',
            parentCategoryId: selectedCategory.value,
          ),
        );
        final displaySubcategoryText = subcat.isArchived
            ? '${subcat.name} (Archived)'
            : subcat.name;

        final categoriesAsync = ref.read(categoriesProvider);
        final categories = categoriesAsync.value ?? const [];
        final cat = categories.firstWhere(
          (c) => c.id == selectedCategory.value,
          orElse: () => CategoryModel(
            id: selectedCategory.value,
            name: selectedCategory.value,
          ),
        );
        final displayCategoryRaw = cat.name;

        final catColor = AppColors.getCategoryColor(displayCategoryRaw);
        final catBg = AppColors.getCategoryBgColor(context, displayCategoryRaw);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => showModalBottomSheet(
            context: context,
            backgroundColor: AppColors.transparent,
            isScrollControlled: true,
            builder: (context) => TxnSubcategoryPickerSheet(
              selectedSubcategory: selectedSubcategory,
              parentCategory: selectedCategory.value,
              isIncome: isIncome,
            ),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: AppSizes.h12),
            child: Row(
              children: [
                Container(
                  width: AppSizes.r(36),
                  height: AppSizes.r(36),
                  decoration: BoxDecoration(
                    color: catColor,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.subdirectory_arrow_right_rounded,
                    color: Colors.white,
                    size: AppSizes.r20,
                  ),
                ),
                SizedBox(width: AppSizes.w16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Subcategory',
                        style: AppTextStyles.body(
                          context,
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurfaceVariant.withOpacity(0.7),
                        ),
                      ),
                      SizedBox(height: AppSizes.h(2)),
                      Text(
                        displaySubcategoryText,
                        style: AppTextStyles.body(context),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.keyboard_arrow_right_rounded,
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurfaceVariant.withOpacity(0.5),
                  size: AppSizes.r20,
                ),
              ],
            ),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
    );
  }

  Widget _buildDateField(
    BuildContext context,
    ValueNotifier<DateTime> selectedDate,
    Function(DateTime, Function(DateTime)) selectDateTime,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => selectDateTime(selectedDate.value, (dt) {
        selectedDate.value = dt;
      }),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: AppSizes.h12),
        child: Row(
          children: [
            Container(
              width: AppSizes.r(36),
              height: AppSizes.r(36),
              decoration: BoxDecoration(
                color: Colors.pink,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.calendar_today_rounded,
                color: Colors.white,
                size: AppSizes.r20,
              ),
            ),
            SizedBox(width: AppSizes.w16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Date & Time',
                    style: AppTextStyles.body(
                      context,
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurfaceVariant.withOpacity(0.7),
                    ),
                  ),
                  SizedBox(height: AppSizes.h(2)),
                  Text(
                    DateFormat(
                      'MMM dd, yyyy • hh:mm a',
                    ).format(selectedDate.value.toLocal()),
                    style: AppTextStyles.body(context),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.keyboard_arrow_right_rounded,
              color: Theme.of(
                context,
              ).colorScheme.onSurfaceVariant.withOpacity(0.5),
              size: AppSizes.r20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSplitItem(
    BuildContext context,
    WidgetRef ref,
    int index,
    TransactionSplit split,
    ValueNotifier<List<TransactionSplit>> splits,
    ValueNotifier<List<TextEditingController>> splitControllers,
    Function(DateTime, Function(DateTime)) selectDateTime,
  ) {
    return const SizedBox.shrink();
  }

  void _showCategoryBottomSheetForSplit(
    BuildContext context,
    WidgetRef ref,
    int index,
    ValueNotifier<List<TransactionSplit>> splits,
    TransactionSplit split,
  ) {
    final isIncome = transaction.type == TransactionType.credit;
    final categoriesAsync = ref.read(categoriesProvider);
    final allCategories =
        categoriesAsync.value?.where((c) => c.isIncome == isIncome).toList() ??
        <CategoryModel>[];
    allCategories.sort((a, b) => a.name.compareTo(b.name));

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      isScrollControlled: true,
      builder: (context) {
        final isDark = AppColors.isDark(context);
        return Container(
          decoration: BoxDecoration(
            color: isDark ? AppColors.surfaceDark : AppColors.white,
            borderRadius: AppSizes.boxBorderRadius,
          ),
          padding: EdgeInsets.fromLTRB(
            AppSizes.w24,
            AppSizes.h12,
            AppSizes.w24,
            AppSizes.h24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: AppSizes.w(48),
                  height: AppSizes.h4,
                  margin: EdgeInsets.only(bottom: AppSizes.h20),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.white.withOpacity(0.12)
                        : AppColors.black.withOpacity(0.08),
                    borderRadius: AppSizes.boxBorderRadius,
                  ),
                ),
              ),
              Text('Select Category', style: AppTextStyles.subHeading(context)),
              SizedBox(height: AppSizes.h16),
              Flexible(
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const BouncingScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: AppSizes.w12,
                    mainAxisSpacing: AppSizes.h12,
                    childAspectRatio: 0.95,
                  ),
                  itemCount: allCategories.length + 1,
                  itemBuilder: (context, indexGrid) {
                    // Last item: Add Custom
                    if (indexGrid == allCategories.length) {
                      return GestureDetector(
                        onTap: () {
                          Navigator.pop(context);
                          _showAddCategoryDialog(
                            context,
                            ref,
                            isIncome: isIncome,
                            onAdded: (cat) {
                              final newList = List<TransactionSplit>.from(
                                splits.value,
                              );
                              newList[index] = TransactionSplit(
                                amount: split.amount,
                                category: cat.id,
                                subcategory: 'General',
                                notes: split.notes,
                              );
                              splits.value = newList;
                            },
                          );
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.transparent,
                            borderRadius: AppSizes.boxBorderRadius,
                            border: Border.all(
                              color: isDark
                                  ? AppColors.white.withOpacity(0.15)
                                  : AppColors.black.withOpacity(0.1),
                              width: 1.0,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: AppSizes.r(44),
                                height: AppSizes.r(44),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withOpacity(0.1),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.add_rounded,
                                  color: AppColors.primary,
                                  size: AppSizes.r24,
                                ),
                              ),
                              SizedBox(height: AppSizes.h8),
                              Text(
                                'Add Custom',
                                style: AppTextStyles.small(
                                  context,
                                  color: AppColors.primary,
                                ),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final catModel = allCategories[indexGrid];
                    final isSelected = split.category == catModel.id;
                    final catColor = AppColors.getCategoryColor(catModel.name);
                    final catBg = AppColors.getCategoryBgColor(
                      context,
                      catModel.name,
                    );

                    return GestureDetector(
                      onTap: () {
                        final newList = List<TransactionSplit>.from(
                          splits.value,
                        );
                        newList[index] = TransactionSplit(
                          amount: split.amount,
                          category: catModel.id,
                          subcategory: 'General',
                          notes: split.notes,
                        );
                        splits.value = newList;
                        Navigator.pop(context);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? catBg
                              : (isDark
                                    ? AppColors.surfaceContainerLowestDark
                                    : AppColors.backgroundLight),
                          borderRadius: AppSizes.boxBorderRadius,
                          border: Border.all(
                            color: isSelected
                                ? catColor
                                : (isDark
                                      ? AppColors.white.withOpacity(0.05)
                                      : AppColors.black.withOpacity(0.04)),
                            width: isSelected ? 2.0 : 1.0,
                          ),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: catColor.withOpacity(0.1),
                                    blurRadius: 8,
                                    offset: const Offset(0, 4),
                                  ),
                                ]
                              : [],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: AppSizes.r(44),
                              height: AppSizes.r(44),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? (isDark
                                          ? AppColors.black.withOpacity(0.2)
                                          : AppColors.white)
                                    : catBg,
                                shape: BoxShape.circle,
                              ),
                              child: CategoryIconWidget(
                                categoryName: catModel.name,
                                emoji: catModel.emoji,
                                color: catColor,
                                size: AppSizes.r24,
                              ),
                            ),
                            SizedBox(height: AppSizes.h8),
                            Text(
                              catModel.name,
                              style: AppTextStyles.small(
                                context,
                                color: isSelected
                                    ? (isDark ? AppColors.white : catColor)
                                    : AppColors.getText(context),
                              ),
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSplitSubcategoryPickerWidget(
    BuildContext context,
    WidgetRef ref,
    int index,
    TransactionSplit split,
    ValueNotifier<List<TransactionSplit>> splits,
  ) {
    final subcategoriesAsync = ref.watch(subcategoriesProvider);
    final isDark = AppColors.isDark(context);
    final categoriesAsync = ref.read(categoriesProvider);
    final catName =
        categoriesAsync.value
            ?.firstWhere(
              (c) => c.id == split.category,
              orElse: () =>
                  CategoryModel(id: split.category, name: split.category),
            )
            .name ??
        split.category;

    final catColor = AppColors.getCategoryColor(catName);

    return subcategoriesAsync.when(
      data: (allSubs) {
        final filteredSubs = allSubs
            .where((s) => s.parentCategoryId == split.category)
            .toList();

        // Check if selected subcategory exists in filtered list, if not add a temporary placeholder model
        final hasSelected = filteredSubs.any((s) => s.id == split.subcategory);
        if (!hasSelected) {
          filteredSubs.add(
            SubcategoryModel(
              id: split.subcategory,
              name: split.subcategory, // using raw value as fallback name
              parentCategoryId: split.category,
            ),
          );
        }

        filteredSubs.sort((a, b) => a.name.compareTo(b.name));

        final selectedSubModel = allSubs.firstWhere(
          (s) => s.id == split.subcategory,
          orElse: () => SubcategoryModel(
            id: split.subcategory,
            name: split.subcategory,
            parentCategoryId: split.category,
          ),
        );

        return GestureDetector(
          onTap: () {
            _showSubcategoryBottomSheetForSplit(
              context,
              ref,
              index,
              splits,
              split,
              filteredSubs,
            );
          },
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: AppSizes.w12,
              vertical: AppSizes.h(10),
            ),
            decoration: BoxDecoration(
              color: isDark
                  ? AppColors.white.withOpacity(0.03)
                  : AppColors.black.withOpacity(0.02),
              border: Border.all(
                color: isDark
                    ? AppColors.white.withOpacity(0.08)
                    : AppColors.black.withOpacity(0.06),
              ),
              borderRadius: AppSizes.boxBorderRadius,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    selectedSubModel.name,
                    style: AppTextStyles.small(context),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: AppSizes.r16,
                  color: catColor,
                ),
              ],
            ),
          ),
        );
      },
      loading: () => Container(
        height: AppSizes.h(38),
        decoration: BoxDecoration(
          color: isDark
              ? AppColors.white.withOpacity(0.03)
              : AppColors.black.withOpacity(0.02),
          border: Border.all(
            color: isDark
                ? AppColors.white.withOpacity(0.08)
                : AppColors.black.withOpacity(0.06),
          ),
          borderRadius: AppSizes.boxBorderRadius,
        ),
        alignment: Alignment.center,
        child: const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
      error: (_, __) => const SizedBox.shrink(),
    );
  }

  void _showSubcategoryBottomSheetForSplit(
    BuildContext context,
    WidgetRef ref,
    int index,
    ValueNotifier<List<TransactionSplit>> splits,
    TransactionSplit split,
    List<SubcategoryModel> subcategories,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      isScrollControlled: true,
      builder: (context) {
        final isDark = AppColors.isDark(context);
        return Container(
          decoration: BoxDecoration(
            color: isDark ? AppColors.surfaceDark : AppColors.white,
            borderRadius: AppSizes.boxBorderRadius,
          ),
          padding: EdgeInsets.fromLTRB(
            AppSizes.w24,
            AppSizes.h12,
            AppSizes.w24,
            AppSizes.h24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: AppSizes.w(48),
                  height: AppSizes.h4,
                  margin: EdgeInsets.only(bottom: AppSizes.h20),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.white.withOpacity(0.12)
                        : AppColors.black.withOpacity(0.08),
                    borderRadius: AppSizes.boxBorderRadius,
                  ),
                ),
              ),
              Text(
                'Select Subcategory',
                style: AppTextStyles.subHeading(context),
              ),
              SizedBox(height: AppSizes.h16),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const BouncingScrollPhysics(),
                  itemCount: subcategories.length + 1,
                  separatorBuilder: (context, idx) => Divider(
                    color: isDark
                        ? AppColors.white.withOpacity(0.05)
                        : AppColors.black.withOpacity(0.04),
                    height: 1,
                  ),
                  itemBuilder: (context, subIndex) {
                    if (subIndex == subcategories.length) {
                      return ListTile(
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: AppSizes.w8,
                          vertical: AppSizes.h4,
                        ),
                        onTap: () {
                          Navigator.pop(context);
                          _showAddSubcategoryDialog(
                            context,
                            ref,
                            category: split.category,
                            onAdded: (newSub) {
                              final newList = List<TransactionSplit>.from(
                                splits.value,
                              );
                              newList[index] = TransactionSplit(
                                amount: split.amount,
                                category: split.category,
                                subcategory: newSub.id,
                                notes: split.notes,
                              );
                              splits.value = newList;
                            },
                          );
                        },
                        leading: Container(
                          width: AppSizes.r(36),
                          height: AppSizes.r(36),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withOpacity(0.1),
                            borderRadius: AppSizes.boxBorderRadius,
                          ),
                          child: Icon(
                            Icons.add_rounded,
                            color: AppColors.primary,
                            size: AppSizes.r20,
                          ),
                        ),
                        title: Text(
                          '+ Add Custom',
                          style: AppTextStyles.body(
                            context,
                            color: AppColors.primary,
                          ),
                        ),
                      );
                    }

                    final subModel = subcategories[subIndex];
                    final isSelected = split.subcategory == subModel.id;
                    final categoriesAsync = ref.read(categoriesProvider);
                    final catName =
                        categoriesAsync.value
                            ?.firstWhere(
                              (c) => c.id == split.category,
                              orElse: () => CategoryModel(
                                id: split.category,
                                name: split.category,
                              ),
                            )
                            .name ??
                        split.category;

                    final activeCatColor = AppColors.getCategoryColor(catName);

                    return ListTile(
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: AppSizes.w8,
                        vertical: AppSizes.h4,
                      ),
                      onTap: () {
                        final newList = List<TransactionSplit>.from(
                          splits.value,
                        );
                        newList[index] = TransactionSplit(
                          amount: split.amount,
                          category: split.category,
                          subcategory: subModel.id,
                          notes: split.notes,
                        );
                        splits.value = newList;
                        Navigator.pop(context);
                      },
                      leading: Container(
                        width: AppSizes.r(36),
                        height: AppSizes.r(36),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? activeCatColor.withOpacity(0.1)
                              : (isDark
                                    ? AppColors.surfaceContainerLowestDark
                                    : AppColors.backgroundLight),
                          borderRadius: AppSizes.boxBorderRadius,
                        ),
                        child: Icon(
                          isSelected
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                          color: isSelected
                              ? activeCatColor
                              : AppColors.getTextMuted(
                                  context,
                                ).withOpacity(0.5),
                          size: AppSizes.r16,
                        ),
                      ),
                      title: Text(
                        subModel.name,
                        style: AppTextStyles.body(
                          context,
                          color: isSelected
                              ? activeCatColor
                              : AppColors.getText(context),
                        ),
                      ),
                      trailing: isSelected
                          ? Icon(
                              Icons.check_rounded,
                              color: activeCatColor,
                              size: AppSizes.r20,
                            )
                          : null,
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSplitSummary(
    BuildContext context,
    ValueNotifier<List<TransactionSplit>> splits,
    TextEditingController amountController,
  ) {
    return SplitSummaryWidget(
      splits: splits,
      amountController: amountController,
    );
  }

  Widget _buildBankPicker(
    BuildContext context,
    ValueNotifier<String?> selectedBankId,
    TextEditingController customBankController,
  ) {
    return BankPickerWidget(
      selectedBankId: selectedBankId,
      customBankController: customBankController,
    );
  }

  Widget _buildPaymentMethodPicker(
    BuildContext context,
    ValueNotifier<String?> selectedPaymentMethodId,
    TextEditingController customPaymentController,
  ) {
    return PaymentMethodPickerWidget(
      selectedPaymentMethodId: selectedPaymentMethodId,
      customPaymentController: customPaymentController,
    );
  }

  void _showAddCategoryDialog(
    BuildContext context,
    WidgetRef ref, {
    required Function(CategoryModel) onAdded,
    required bool isIncome,
  }) {
    final controller = TextEditingController();
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return Consumer(
          builder: (context, ref, child) {
            final isDark = AppColors.isDark(context);
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: isDark ? AppColors.surfaceDark : AppColors.white,
                  borderRadius: AppSizes.boxBorderRadius,
                ),
                padding: EdgeInsets.fromLTRB(
                  AppSizes.w24,
                  AppSizes.h12,
                  AppSizes.w24,
                  AppSizes.h24,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: AppSizes.w(48),
                          height: AppSizes.h4,
                          margin: EdgeInsets.only(bottom: AppSizes.h20),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.white.withOpacity(0.12)
                                : AppColors.black.withOpacity(0.08),
                            borderRadius: AppSizes.boxBorderRadius,
                          ),
                        ),
                      ),
                      Text(
                        'New Main Category',
                        style: AppTextStyles.heading(context),
                      ),
                      SizedBox(height: AppSizes.h16),
                      AppTextField(
                        controller: controller,
                        autofocus: true,
                        maxLength: 15,
                        hintText: 'Enter name (e.g. Business, Hobby)',
                        prefixIcon: Icon(
                          Icons.category_rounded,
                          color: AppColors.primary,
                          size: AppSizes.r20,
                        ),
                      ),
                      SizedBox(height: AppSizes.h24),
                      Row(
                        children: [
                          Expanded(
                            child: TextButton(
                              onPressed: () => Navigator.pop(context),
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.symmetric(
                                  vertical: AppSizes.h16,
                                ),
                              ),
                              child: Text(
                                'Cancel',
                                style: AppTextStyles.body(
                                  context,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: AppSizes.w16),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () async {
                                final name = controller.text.trim();
                                if (name.isNotEmpty) {
                                  final newCat = await ref
                                      .read(categoriesProvider.notifier)
                                      .addCategory(name, isIncome: isIncome);
                                  onAdded(newCat);
                                  if (context.mounted) Navigator.pop(context);
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: AppColors.white,
                                padding: EdgeInsets.symmetric(
                                  vertical: AppSizes.h16,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: AppSizes.boxBorderRadius,
                                ),
                                elevation: 0,
                              ),
                              child: Text(
                                'Add',
                                style: AppTextStyles.body(
                                  context,
                                  color: AppColors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showAddSubcategoryDialog(
    BuildContext context,
    WidgetRef ref, {
    required String category,
    required Function(SubcategoryModel) onAdded,
    bool isIncome = false,
  }) {
    final controller = TextEditingController();
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return Consumer(
          builder: (context, ref, child) {
            final isDark = AppColors.isDark(context);
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: isDark ? AppColors.surfaceDark : AppColors.white,
                  borderRadius: AppSizes.boxBorderRadius,
                ),
                padding: EdgeInsets.fromLTRB(
                  AppSizes.w24,
                  AppSizes.h12,
                  AppSizes.w24,
                  AppSizes.h24,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: AppSizes.w(48),
                          height: AppSizes.h4,
                          margin: EdgeInsets.only(bottom: AppSizes.h20),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.white.withOpacity(0.12)
                                : AppColors.black.withOpacity(0.08),
                            borderRadius: AppSizes.boxBorderRadius,
                          ),
                        ),
                      ),
                      Text(
                        'New Subcategory',
                        style: AppTextStyles.heading(context),
                      ),
                      SizedBox(height: AppSizes.h16),
                      AppTextField(
                        controller: controller,
                        autofocus: true,
                        maxLength: 20,
                        hintText: 'Enter name (e.g. Netflix, Gym)',
                        prefixIcon: Icon(
                          Icons.subdirectory_arrow_right_rounded,
                          color: AppColors.primary,
                          size: AppSizes.r20,
                        ),
                      ),
                      SizedBox(height: AppSizes.h24),
                      Row(
                        children: [
                          Expanded(
                            child: TextButton(
                              onPressed: () => Navigator.pop(context),
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.symmetric(
                                  vertical: AppSizes.h16,
                                ),
                              ),
                              child: Text(
                                'Cancel',
                                style: AppTextStyles.body(
                                  context,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: AppSizes.w16),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () async {
                                final name = controller.text.trim();
                                if (name.isNotEmpty) {
                                  final newSub = await ref
                                      .read(subcategoriesProvider.notifier)
                                      .addSubcategory(
                                        name,
                                        category,
                                        isIncome: isIncome,
                                      );
                                  onAdded(newSub);
                                  if (context.mounted) Navigator.pop(context);
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: AppColors.white,
                                padding: EdgeInsets.symmetric(
                                  vertical: AppSizes.h16,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: AppSizes.boxBorderRadius,
                                ),
                                elevation: 0,
                              ),
                              child: Text(
                                'Add',
                                style: AppTextStyles.body(
                                  context,
                                  color: AppColors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildTypePicker(
    BuildContext context,
    ValueNotifier<TransactionType> selectedType,
    ValueNotifier<String> selectedCategory,
    ValueNotifier<String> selectedSubcategory,
  ) {
    final isIncome = selectedType.value == TransactionType.credit;
    final color = isIncome ? AppColors.success : AppColors.error;
    final icon = isIncome
        ? Icons.arrow_downward_rounded
        : Icons.arrow_upward_rounded;
    final typeName = isIncome ? 'Credit' : 'Debit';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
        Future.delayed(const Duration(milliseconds: 50), () {
          if (!context.mounted) return;
          showModalBottomSheet(
            context: context,
            backgroundColor: AppColors.transparent,
            isScrollControlled: true,
            builder: (modalContext) => Container(
              decoration: BoxDecoration(
                color: AppColors.isDark(modalContext)
                    ? AppColors.surfaceDark
                    : AppColors.white,
                borderRadius: AppSizes.boxBorderRadius,
              ),
              padding: EdgeInsets.fromLTRB(
                AppSizes.w24,
                AppSizes.h12,
                AppSizes.w24,
                AppSizes.h24,
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: AppSizes.w(48),
                        height: AppSizes.h4,
                        margin: EdgeInsets.only(bottom: AppSizes.h20),
                        decoration: BoxDecoration(
                          color: AppColors.isDark(modalContext)
                              ? AppColors.white.withOpacity(0.12)
                              : AppColors.black.withOpacity(0.08),
                          borderRadius: AppSizes.boxBorderRadius,
                        ),
                      ),
                    ),
                    Text(
                      'Select Type',
                      style: AppTextStyles.subHeading(
                        modalContext,
                      ).copyWith(fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: AppSizes.h16),
                    ListTile(
                      leading: Container(
                        padding: EdgeInsets.all(AppSizes.r8),
                        decoration: BoxDecoration(
                          color: AppColors.error,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.arrow_upward_rounded,
                          color: Colors.white,
                          size: AppSizes.r20,
                        ),
                      ),
                      title: Text(
                        'Debit',
                        style: AppTextStyles.body(modalContext),
                      ),
                      trailing: !isIncome
                          ? Icon(Icons.check_rounded, color: AppColors.error)
                          : null,
                      onTap: () {
                        if (selectedType.value != TransactionType.debit) {
                          selectedType.value = TransactionType.debit;
                          selectedCategory.value = 'Other';
                          selectedSubcategory.value = 'General';
                        }
                        Navigator.pop(modalContext);
                      },
                    ),
                    Divider(
                      color: AppColors.isDark(modalContext)
                          ? AppColors.white.withOpacity(0.05)
                          : AppColors.black.withOpacity(0.04),
                    ),
                    ListTile(
                      leading: Container(
                        padding: EdgeInsets.all(AppSizes.r8),
                        decoration: BoxDecoration(
                          color: AppColors.success,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.arrow_downward_rounded,
                          color: Colors.white,
                          size: AppSizes.r20,
                        ),
                      ),
                      title: Text(
                        'Credit',
                        style: AppTextStyles.body(modalContext),
                      ),
                      trailing: isIncome
                          ? Icon(Icons.check_rounded, color: AppColors.success)
                          : null,
                      onTap: () {
                        if (selectedType.value != TransactionType.credit) {
                          selectedType.value = TransactionType.credit;
                          selectedCategory.value = 'Salary';
                          selectedSubcategory.value = 'General';
                        }
                        Navigator.pop(modalContext);
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        });
      },

      child: Padding(
        padding: EdgeInsets.symmetric(vertical: AppSizes.h12),
        child: Row(
          children: [
            Container(
              width: AppSizes.r(36),
              height: AppSizes.r(36),
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: Icon(icon, color: Colors.white, size: AppSizes.r20),
            ),
            SizedBox(width: AppSizes.w16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Transaction Type',
                    style: AppTextStyles.body(
                      context,
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurfaceVariant.withOpacity(0.7),
                    ),
                  ),
                  SizedBox(height: AppSizes.h(2)),
                  Text(typeName, style: AppTextStyles.body(context)),
                ],
              ),
            ),
            Icon(
              Icons.keyboard_arrow_right_rounded,
              color: Theme.of(
                context,
              ).colorScheme.onSurfaceVariant.withOpacity(0.5),
              size: AppSizes.r20,
            ),
          ],
        ),
      ),
    );
  }
}
