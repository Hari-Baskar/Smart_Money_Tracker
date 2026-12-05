import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:smart_money_tracker/core/constants/app_colors.dart';
import 'package:smart_money_tracker/core/constants/app_sizes.dart';
import 'package:smart_money_tracker/core/constants/payment_constants.dart';
import 'package:smart_money_tracker/core/theme/app_text_styles.dart';
import '../providers/custom_asset_provider.dart';
import 'package:smart_money_tracker/core/common/widgets/primary_button.dart';
import 'package:smart_money_tracker/core/common/widgets/app_text_field.dart';
import 'package:smart_money_tracker/core/common/widgets/modal_action_sheet.dart';
import 'package:smart_money_tracker/features/dashboard/presentation/providers/transaction_provider.dart';

class PaymentMethodPickerWidget extends ConsumerWidget {
  final ValueNotifier<String?> selectedPaymentMethodId;
  final TextEditingController customPaymentController;
  final bool showArrow;
  final bool isCompact;

  const PaymentMethodPickerWidget({
    super.key,
    required this.selectedPaymentMethodId,
    required this.customPaymentController,
    this.showArrow = true,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customAssetsAsync = ref.watch(customAssetsProvider);
    final customAssets = customAssetsAsync.value ?? const [];

    String paymentName = 'None';
    final paymentId = selectedPaymentMethodId.value;
    if (paymentId != null) {
      final customPayment = customAssets
          .where((a) => a.id == paymentId && a.type == 'payment_method')
          .firstOrNull;
      if (customPayment != null) {
        paymentName = customPayment.isArchived
            ? '${customPayment.name} (Archived)'
            : customPayment.name;
      } else {
        paymentName =
            PaymentConstants.getPaymentMethodName(paymentId) ?? 'None';
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            FocusManager.instance.primaryFocus?.unfocus();
            Future.delayed(const Duration(milliseconds: 50), () {
              if (context.mounted) _showPaymentMethodBottomSheet(context);
            });
          },
          child: Padding(
            padding: EdgeInsets.symmetric(
              vertical: isCompact ? AppSizes.h8 : AppSizes.h12,
              horizontal: isCompact ? AppSizes.w8 : 0,
            ),
            child: isCompact
                ? Text(
                    paymentName == 'None' ? 'Payment Method' : paymentName,
                    style: AppTextStyles.body(context),
                  )
                : Row(
                    children: [
                      Container(
                        width: AppSizes.r(36),
                        height: AppSizes.r(36),
                        decoration: const BoxDecoration(
                          color: AppColors.indigo,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.payment_rounded,
                          color: AppColors.white,
                          size: AppSizes.r20,
                        ),
                      ),
                      SizedBox(width: AppSizes.w16),
                      Builder(
                        builder: (context) {
                          final content = Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Payment Method',
                                style: AppTextStyles.body(
                                  context,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant
                                      .withOpacity(0.7),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              SizedBox(height: AppSizes.h(2)),
                              Text(
                                paymentName,
                                style: AppTextStyles.body(context),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          );
                          return showArrow
                              ? Expanded(child: content)
                              : Container(
                                  constraints: BoxConstraints(
                                    maxWidth: AppSizes.w(150),
                                  ),
                                  child: content,
                                );
                        },
                      ),
                      if (showArrow)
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
        ),
      ],
    );
  }

  void _showPaymentMethodBottomSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return _PaymentMethodBottomSheet(
          selectedPaymentMethodId: selectedPaymentMethodId,
        );
      },
    );
  }
}

class _PaymentMethodBottomSheet extends ConsumerStatefulWidget {
  final ValueNotifier<String?> selectedPaymentMethodId;

  const _PaymentMethodBottomSheet({required this.selectedPaymentMethodId});

  @override
  ConsumerState<_PaymentMethodBottomSheet> createState() =>
      _PaymentMethodBottomSheetState();
}

class _PaymentMethodBottomSheetState
    extends ConsumerState<_PaymentMethodBottomSheet> {
  bool _showAllMethods = false;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);

    // Watch custom assets for payment methods
    final customAssetsAsync = ref.watch(customAssetsProvider);
    final customAssets = customAssetsAsync.value ?? const [];
    final customMethods = customAssets
        .where((a) => a.type == 'payment_method')
        .toList();
    customMethods.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );

    // Master list of standard methods sorted alphabetically
    final allMethods =
        List<PaymentMethodModel>.from(PaymentConstants.paymentMethods)
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );

    // Watch recent transactions to derive recently used payment method IDs
    final transactionsAsync = ref.watch(transactionsProvider);
    final transactions = transactionsAsync.value ?? const [];
    final recentMethodIds = <String>[];
    for (final t in transactions) {
      final pId = t.paymentMethodId;
      if (pId != null && pId.isNotEmpty && !recentMethodIds.contains(pId)) {
        recentMethodIds.add(pId);
      }
    }

    final selectedId = widget.selectedPaymentMethodId.value;

    final standardMethodsToShow = allMethods.where((method) {
      return recentMethodIds.contains(method.id) || method.id == selectedId;
    }).toList();

    // Sort recently used methods by order of recency
    standardMethodsToShow.sort((a, b) {
      final aIdx = recentMethodIds.indexOf(a.id);
      final bIdx = recentMethodIds.indexOf(b.id);
      if (aIdx != -1 && bIdx != -1) return aIdx.compareTo(bIdx);
      if (aIdx != -1) return -1;
      if (bIdx != -1) return 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    final limitedMethodsToShow = standardMethodsToShow.take(3).toList();
    if (selectedId != null &&
        !limitedMethodsToShow.any((m) => m.id == selectedId)) {
      final selMethod =
          allMethods.where((m) => m.id == selectedId).firstOrNull;
      if (selMethod != null) limitedMethodsToShow.add(selMethod);
    }

    final showAll = _showAllMethods ||
        limitedMethodsToShow.isEmpty ||
        limitedMethodsToShow.length >= allMethods.length;
    final displayedMethods = showAll ? allMethods : limitedMethodsToShow;

    return Container(
      height: MediaQuery.of(context).size.height * 0.72,
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppSizes.r16)),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSizes.w24,
        AppSizes.h12,
        AppSizes.w24,
        AppSizes.h24,
      ),
      child: Column(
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Select Payment Method',
                style: AppTextStyles.subHeading(
                  context,
                ).copyWith(fontWeight: FontWeight.bold),
              ),
              IconButton(
                icon: Icon(
                  Icons.close_rounded,
                  color: AppColors.getTextMuted(context),
                ),
                onPressed: () => Navigator.pop(context),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
          SizedBox(height: AppSizes.h16),
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              children: [
                _buildNoneOption(context),
                Divider(
                  color: isDark
                      ? AppColors.white.withOpacity(0.05)
                      : AppColors.black.withOpacity(0.04),
                  height: 1,
                ),
                _buildCustomOption(context),
                Divider(
                  color: isDark
                      ? AppColors.white.withOpacity(0.05)
                      : AppColors.black.withOpacity(0.04),
                  height: 1,
                ),

                // ── Custom Methods Section ──
                if (customMethods.isNotEmpty) ...[
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSizes.h8),
                    child: Text(
                      'Custom Methods',
                      style: AppTextStyles.body(
                        context,
                        color: AppColors.getTextMuted(context),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  ...customMethods.map(
                    (method) => _buildMethodTile(
                      context,
                      method.id,
                      method.name,
                      isCustom: true,
                      isArchived: method.isArchived,
                    ),
                  ),
                  Divider(
                    color: isDark
                        ? AppColors.white.withOpacity(0.05)
                        : AppColors.black.withOpacity(0.04),
                    height: 1,
                  ),
                ],

                // ── Standard Methods Section ──
                ...displayedMethods.map(
                  (method) => _buildMethodTile(
                    context,
                    method.id,
                    method.name,
                    isCustom: false,
                  ),
                ),

                if (!showAll) ...[
                  Divider(
                    color: isDark
                        ? AppColors.white.withOpacity(0.05)
                        : AppColors.black.withOpacity(0.04),
                    height: 1,
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: AppSizes.w8,
                      vertical: AppSizes.h4,
                    ),
                    leading: Icon(
                      Icons.payment_outlined,
                      color: AppColors.getTextMuted(context),
                      size: AppSizes.r20,
                    ),
                    title: Text(
                      'Show All Payment Methods',
                      style: AppTextStyles.body(context),
                    ),
                    trailing: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: AppColors.getTextMuted(context),
                      size: AppSizes.r20,
                    ),
                    onTap: () {
                      setState(() {
                        _showAllMethods = true;
                      });
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoneOption(BuildContext context) {
    final isSelected = widget.selectedPaymentMethodId.value == null;
    return ListTile(
      contentPadding: EdgeInsets.symmetric(
        horizontal: AppSizes.w8,
        vertical: AppSizes.h4,
      ),
      leading: Icon(
        isSelected ? Icons.check_circle_rounded : Icons.circle_outlined,
        color: isSelected
            ? AppColors.getText(context)
            : AppColors.getTextMuted(context).withValues(alpha: 0.5),
        size: AppSizes.r20,
      ),
      title: Text(
        'None',
        style: AppTextStyles.body(
          context,
          fontWeight: FontWeight.w500,
          color: AppColors.getText(context),
        ),
      ),
      onTap: () {
        widget.selectedPaymentMethodId.value = null;
        Navigator.pop(context);
      },
    );
  }

  Widget _buildCustomOption(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.symmetric(
        horizontal: AppSizes.w8,
        vertical: AppSizes.h4,
      ),
      leading: Icon(
        Icons.add_rounded,
        color: AppColors.getTextMuted(context),
        size: AppSizes.r20,
      ),
      title: Text('Add Custom', style: AppTextStyles.body(context)),
      trailing: null,
      onTap: () {
        _showAddCustomPaymentDialog(context);
      },
    );
  }

  void _showAddCustomPaymentDialog(BuildContext context) {
    final controller = TextEditingController();
    final paymentIdNotifier =
        widget.selectedPaymentMethodId; // capture before potential disposal
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      isScrollControlled: true,
      builder: (modalContext) {
        return Consumer(
          builder: (_, freshRef, __) {
            final isDark = AppColors.isDark(modalContext);
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(modalContext).viewInsets.bottom,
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
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: AppSizes.w(48),
                            height: AppSizes.h4,
                            margin: EdgeInsets.only(bottom: AppSizes.h24),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? AppColors.white.withOpacity(0.12)
                                  : AppColors.black.withOpacity(0.08),
                              borderRadius: AppSizes.boxBorderRadius,
                            ),
                          ),
                        ),
                            Text(
                              'Add Payment Method',
                              style: AppTextStyles.subHeading(
                                modalContext,
                              ).copyWith(fontWeight: FontWeight.bold),
                            ),

                        SizedBox(height: AppSizes.h24),
                        AppTextField(
                          controller: controller,
                          autofocus: true,
                          maxLength: 30,
                          hintText: 'e.g. Credit Card, PayPal',
                          prefixIcon: Icon(
                            Icons.payment_rounded,
                            color: AppColors.primary,
                            size: AppSizes.r20,
                          ),
                        ),
                        SizedBox(height: AppSizes.h24),
                        Container(
                          padding: EdgeInsets.all(AppSizes.r16),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.surfaceContainerLowestDark
                                : AppColors.surfaceContainerLight,
                            borderRadius: AppSizes.boxBorderRadius,
                            border: Border.all(
                              color: isDark
                                  ? AppColors.white.withOpacity(0.05)
                                  : AppColors.black.withOpacity(0.05),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: EdgeInsets.all(AppSizes.r8),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withOpacity(0.1),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.info_outline_rounded,
                                  color: AppColors.primary,
                                  size: AppSizes.r16,
                                ),
                              ),
                              SizedBox(width: AppSizes.w16),
                              Expanded(
                                child: Text(
                                  'Choose a descriptive name for this payment method.',
                                  style: AppTextStyles.body(
                                    modalContext,
                                    color: AppColors.getTextMuted(modalContext),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: AppSizes.h32),
                        Row(
                          children: [
                            Expanded(
                              child: PrimaryButton(
                                text: 'Add Method',
                                isExpanded: true,
                                onPressed: () async {
                                  final name = controller.text.trim();
                                  if (name.isNotEmpty) {
                                    final newId = await freshRef
                                        .read(customAssetsProvider.notifier)
                                        .addCustomAsset(name, 'payment_method');
                                    paymentIdNotifier.value = newId;
                                    if (modalContext.mounted) {
                                      Navigator.pop(modalContext);
                                    }
                                    if (context.mounted) {
                                      Navigator.pop(context);
                                    }
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMethodTile(
    BuildContext context,
    String id,
    String name, {
    required bool isCustom,
    bool isArchived = false,
  }) {
    final isSelected = widget.selectedPaymentMethodId.value == id;
    return ListTile(
      contentPadding: EdgeInsets.symmetric(
        horizontal: AppSizes.w8,
        vertical: AppSizes.h4,
      ),
      leading: Icon(
        isSelected ? Icons.check_circle_rounded : Icons.circle_outlined,
        color: isSelected
            ? AppColors.getText(context)
            : AppColors.getTextMuted(context).withValues(alpha: 0.5),
        size: AppSizes.r20,
      ),
      title: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: name,
              style: AppTextStyles.body(
                context,
                fontWeight: FontWeight.w500,
                color: AppColors.getText(context),
              ),
            ),
            if (isArchived)
              TextSpan(
                text: ' (Archived)',
                style: AppTextStyles.body(context, color: AppColors.error),
              ),
          ],
        ),
      ),
      onTap: () {
        widget.selectedPaymentMethodId.value = id;
        Navigator.pop(context);
      },
      onLongPress: isCustom
          ? () {
              _showManageMethodSheet(context, id, name, isArchived: isArchived);
            }
          : null,
    );
  }

  void _showManageMethodSheet(
    BuildContext context,
    String id,
    String name, {
    bool isArchived = false,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      builder: (bottomSheetContext) {
        return ModalActionSheet(
          children: [
            ModalActionItem(
              icon: Icons.edit_outlined,
              title: 'Edit payment method',
              onTap: () {
                Navigator.pop(bottomSheetContext);
                _showRenameMethodDialog(context, id, name);
              },
            ),
            if (isArchived)
              Consumer(
                builder: (context, ref, _) {
                  return ModalActionItem(
                    icon: Icons.unarchive_outlined,
                    title: 'Unarchive payment method',
                    onTap: () async {
                      final notifier = ref.read(
                        customAssetsProvider.notifier,
                      );
                      Navigator.pop(bottomSheetContext);
                      await notifier.unarchiveCustomAsset(id);
                    },
                  );
                },
              ),
            ModalActionItem(
              icon: Icons.delete_outline_rounded,
              title: 'Delete payment method',
              isDestructive: true,
              onTap: () {
                Navigator.pop(bottomSheetContext);
                _showDeleteMethodDialog(
                  context,
                  id,
                  name,
                  isArchived: isArchived,
                );
              },
            ),
          ],
        );
      },
    );
  }

  void _showRenameMethodDialog(BuildContext context, String id, String name) {
    final controller = TextEditingController(text: name);
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      isScrollControlled: true,
      builder: (modalContext) {
        return Consumer(
          builder: (_, freshRef, __) {
            final isDark = AppColors.isDark(modalContext);
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(modalContext).viewInsets.bottom,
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
                child: SafeArea(
                  top: false,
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
                              'Rename Payment Method',
                              style: AppTextStyles.subHeading(
                                modalContext,
                              ).copyWith(fontWeight: FontWeight.bold),
                            ),
                        SizedBox(height: AppSizes.h8),
                        Text(
                          'This will change the name across all past and future transactions.',
                          style: AppTextStyles.body(modalContext).copyWith(
                            color: AppColors.getTextMuted(modalContext),
                          ),
                        ),
                        SizedBox(height: AppSizes.h16),
                        AppTextField(
                          controller: controller,
                          autofocus: true,
                          maxLength: 30,
                          hintText: 'Enter new name',
                          prefixIcon: Icon(
                            Icons.edit_note_rounded,
                            color: AppColors.primary,
                            size: AppSizes.r20,
                          ),
                        ),
                        SizedBox(height: AppSizes.h24),
                        Row(
                          children: [
                            Expanded(
                              child: PrimaryButton(
                                text: 'Save Payment Method',
                                isExpanded: true,
                                onPressed: () async {
                                  final newName = controller.text.trim();
                                  if (newName.isNotEmpty) {
                                    await freshRef
                                        .read(customAssetsProvider.notifier)
                                        .renameCustomAsset(id, newName);
                                    if (modalContext.mounted)
                                      Navigator.pop(modalContext);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showDeleteMethodDialog(
    BuildContext context,
    String id,
    String name, {
    bool isArchived = false,
  }) {
    final paymentIdNotifier =
        widget.selectedPaymentMethodId; // capture before potential disposal
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      builder: (modalContext) {
        return Consumer(
          builder: (_, freshRef, __) {
            final isDark = AppColors.isDark(modalContext);
            final transactionsAsync = freshRef.watch(transactionsProvider);
            final transactions = transactionsAsync.value ?? const [];
            final dependencies = transactions
                .where((t) => t.paymentMethodId == id)
                .length;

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
              child: SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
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
                          dependencies > 0 && !isArchived
                              ? 'Archive Payment Method?'
                              : 'Delete Payment Method?',
                          style: AppTextStyles.subHeading(
                            modalContext,
                          ).copyWith(fontWeight: FontWeight.bold),
                        ),
                    SizedBox(height: AppSizes.h8),
                    Text(
                      dependencies > 0 && !isArchived
                          ? 'This payment method is used in $dependencies transaction(s). It will be archived instead of deleted, keeping your transaction history intact. It will no longer appear in selection menus.'
                          : (dependencies > 0 && isArchived
                                ? 'This archived payment method is still used in $dependencies transaction(s) and cannot be permanently deleted. Please reassign those transactions first.'
                                : 'This will permanently delete the custom payment method "$name". This action cannot be undone.'),
                      style: AppTextStyles.body(
                        modalContext,
                      ).copyWith(color: AppColors.getTextMuted(modalContext)),
                    ),
                    if (!(isArchived && dependencies > 0)) ...[
                      SizedBox(height: AppSizes.h24),
                      Row(
                        children: [
                          Expanded(
                            child: PrimaryButton(
                              text: dependencies > 0 && !isArchived
                                  ? 'Archive Method'
                                  : 'Delete Method',
                              isExpanded: true,
                              backgroundColor: dependencies > 0 && !isArchived
                                  ? AppColors.primary
                                  : AppColors.error,
                              onPressed: () async {
                                if (dependencies > 0 && !isArchived) {
                                  await freshRef
                                      .read(customAssetsProvider.notifier)
                                      .archiveCustomAsset(id);
                                } else {
                                  await freshRef
                                      .read(customAssetsProvider.notifier)
                                      .deleteCustomAsset(id);
                                }
                                if (paymentIdNotifier.value == id) {
                                  paymentIdNotifier.value = null;
                                }
                                if (modalContext.mounted)
                                  Navigator.pop(modalContext);
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
