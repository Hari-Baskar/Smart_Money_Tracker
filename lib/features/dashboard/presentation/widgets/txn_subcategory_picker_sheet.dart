import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_money_tracker/core/constants/app_colors.dart';
import 'package:smart_money_tracker/core/constants/app_sizes.dart';
import 'package:smart_money_tracker/core/models/transaction_model.dart';
import 'package:smart_money_tracker/core/theme/app_text_styles.dart';
import 'package:smart_money_tracker/core/utils/app_toast.dart';
import 'package:smart_money_tracker/features/dashboard/presentation/providers/transaction_provider.dart';
import 'package:smart_money_tracker/core/common/widgets/primary_button.dart';
import 'package:smart_money_tracker/core/common/widgets/app_text_field.dart';
import 'package:smart_money_tracker/core/common/widgets/modal_action_sheet.dart';
import '../providers/subcategory_provider.dart';

class TxnSubcategoryPickerSheet extends ConsumerStatefulWidget {
  final ValueNotifier<String> selectedSubcategory;
  final String parentCategory; // Stores Category ID
  final bool? isIncome;
  final bool showAllOption;

  const TxnSubcategoryPickerSheet({
    super.key,
    required this.selectedSubcategory,
    required this.parentCategory,
    this.isIncome,
    this.showAllOption = false,
  });

  @override
  ConsumerState<TxnSubcategoryPickerSheet> createState() =>
      _TxnSubcategoryPickerSheetState();
}

class _TxnSubcategoryPickerSheetState
    extends ConsumerState<TxnSubcategoryPickerSheet> {
  bool _showAllSubcategories = false;
  Set<String> _hiddenRecentIds = {};

  @override
  void initState() {
    super.initState();
    _loadHiddenRecents();
  }

  Future<void> _loadHiddenRecents() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList('hidden_recent_subcategories') ?? [];
    if (mounted) {
      setState(() {
        _hiddenRecentIds = list.toSet();
      });
    }
  }

  Future<void> _hideFromRecents(SubcategoryModel sub) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList('hidden_recent_subcategories') ?? [];
    var changed = false;
    if (!list.contains(sub.id)) {
      list.add(sub.id);
      changed = true;
    }
    if (!list.contains(sub.name)) {
      list.add(sub.name);
      changed = true;
    }
    if (changed) {
      await prefs.setStringList('hidden_recent_subcategories', list);
    }
    if (mounted) {
      setState(() {
        _hiddenRecentIds = {..._hiddenRecentIds, sub.id, sub.name};
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final allSubcategoriesAsync = ref.watch(subcategoriesProvider);
    final allSubcategories = allSubcategoriesAsync.value ?? const [];

    // Filter subcategories by category ID
    final subcategories = allSubcategories
        .where((s) => s.parentCategoryId == widget.parentCategory)
        .toList();

    final categoriesAsync = ref.watch(categoriesProvider);
    final categories = categoriesAsync.value ?? const [];
    String resolveCategory(String id) {
      final match = categories.where((c) => c.id == id).firstOrNull;
      return match?.name ?? id;
    }

    final parentCategoryName = resolveCategory(widget.parentCategory);

    // Watch transactions to derive recently used subcategories
    final transactionsAsync = ref.watch(transactionsProvider);
    final transactions = transactionsAsync.value ?? const [];

    final recentSubcategoryIds = <String>[];
    for (final t in transactions) {
      if (t.category == widget.parentCategory ||
          t.category == parentCategoryName) {
        final subVal = t.subcategory;
        if (subVal.isNotEmpty) {
          final match = subcategories
              .where(
                (s) =>
                    s.id == subVal ||
                    s.name.toLowerCase() == subVal.toLowerCase(),
              )
              .firstOrNull;
          if (match != null && !recentSubcategoryIds.contains(match.id)) {
            recentSubcategoryIds.add(match.id);
          }
        }
      }
      for (final split in t.splits) {
        if (split.category == widget.parentCategory ||
            split.category == parentCategoryName) {
          final subVal = split.subcategory;
          if (subVal.isNotEmpty) {
            final match = subcategories
                .where(
                  (s) =>
                      s.id == subVal ||
                      s.name.toLowerCase() == subVal.toLowerCase(),
                )
                .firstOrNull;
            if (match != null && !recentSubcategoryIds.contains(match.id)) {
              recentSubcategoryIds.add(match.id);
            }
          }
        }
      }
    }

    final selectedVal = widget.selectedSubcategory.value;

    final recentSubcategoriesToShow = subcategories.where((sub) {
      if (_hiddenRecentIds.contains(sub.id) ||
          _hiddenRecentIds.contains(sub.name)) {
        return false;
      }
      return recentSubcategoryIds.contains(sub.id) ||
          sub.id == selectedVal ||
          sub.name == selectedVal;
    }).toList();

    // Sort recent subcategories by recency
    recentSubcategoriesToShow.sort((a, b) {
      final aIdx = recentSubcategoryIds.indexOf(a.id);
      final bIdx = recentSubcategoryIds.indexOf(b.id);
      if (aIdx != -1 && bIdx != -1) return aIdx.compareTo(bIdx);
      if (aIdx != -1) return -1;
      if (bIdx != -1) return 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    final limitedSubcategoriesToShow =
        recentSubcategoriesToShow.take(8).toList();
    if (selectedVal.isNotEmpty &&
        selectedVal != 'All' &&
        !limitedSubcategoriesToShow.any(
          (s) => s.id == selectedVal || s.name == selectedVal,
        )) {
      final selSub = subcategories
          .where((s) => s.id == selectedVal || s.name == selectedVal)
          .firstOrNull;
      if (selSub != null) limitedSubcategoriesToShow.add(selSub);
    }

    // Sort the recent 7-8 in alphabetical order A-Z
    limitedSubcategoriesToShow.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );

    // Master list sorted alphabetically A-Z
    final allSortedSubcategories = List<SubcategoryModel>.from(subcategories)
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    final showAll = _showAllSubcategories ||
        limitedSubcategoriesToShow.isEmpty ||
        limitedSubcategoriesToShow.length >= subcategories.length;

    final displayedSubcategories =
        showAll ? allSortedSubcategories : limitedSubcategoriesToShow;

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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Select Subcategory',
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
          Flexible(
            child: ListView(
              shrinkWrap: true,
              physics: const BouncingScrollPhysics(),
              children: [
                if (widget.showAllOption) ...[
                  _buildAllOption(context),
                  Divider(
                    color: isDark
                        ? AppColors.white.withOpacity(0.05)
                        : AppColors.black.withOpacity(0.04),
                    height: 1,
                  ),
                ],
                ...displayedSubcategories.map((sub) {
                  final isRecent = recentSubcategoryIds.contains(sub.id) &&
                      !_hiddenRecentIds.contains(sub.id);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildSubcategoryTile(context, sub, isRecent: isRecent),
                      Divider(
                        color: isDark
                            ? AppColors.white.withOpacity(0.05)
                            : AppColors.black.withOpacity(0.04),
                        height: 1,
                      ),
                    ],
                  );
                }),
                if (!showAll) ...[
                  ListTile(
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: AppSizes.w8,
                      vertical: AppSizes.h4,
                    ),
                    leading: Icon(
                      Icons.category_outlined,
                      color: AppColors.getTextMuted(context),
                      size: AppSizes.r20,
                    ),
                    title: Text(
                      'Show All Subcategories',
                      style: AppTextStyles.body(context),
                    ),
                    trailing: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: AppColors.getTextMuted(context),
                      size: AppSizes.r20,
                    ),
                    onTap: () {
                      setState(() {
                        _showAllSubcategories = true;
                      });
                    },
                  ),
                  Divider(
                    color: isDark
                        ? AppColors.white.withOpacity(0.05)
                        : AppColors.black.withOpacity(0.04),
                    height: 1,
                  ),
                ],
                _buildAddCustomTile(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAllOption(BuildContext context) {
    final isSelected = widget.selectedSubcategory.value == 'All';

    return ListTile(
      contentPadding: EdgeInsets.symmetric(
        horizontal: AppSizes.w8,
        vertical: AppSizes.h4,
      ),
      onTap: () {
        widget.selectedSubcategory.value = 'All';
        Navigator.pop(context);
      },
      leading: Icon(
        isSelected ? Icons.check_circle_rounded : Icons.pie_chart_rounded,
        color: isSelected
            ? AppColors.getText(context)
            : AppColors.getTextMuted(context).withValues(alpha: 0.5),
        size: AppSizes.r20,
      ),
      title: Text(
        'All Subcategories',
        style: AppTextStyles.body(
          context,
          fontWeight: FontWeight.w500,
          color: AppColors.getText(context),
        ),
      ),
    );
  }

  Widget _buildSubcategoryTile(
    BuildContext context,
    SubcategoryModel sub, {
    bool isRecent = false,
  }) {
    final isSelected = widget.selectedSubcategory.value == sub.id ||
        widget.selectedSubcategory.value == sub.name;

    final canManageCustom = sub.isCustom && sub.name != 'General';
    final hasLongPress = isRecent || canManageCustom;

    return ListTile(
      contentPadding: EdgeInsets.symmetric(
        horizontal: AppSizes.w8,
        vertical: AppSizes.h4,
      ),
      onTap: () {
        widget.selectedSubcategory.value = sub.id;
        Navigator.pop(context);
      },
      onLongPress: hasLongPress
          ? () {
              _showManageSubcategorySheet(
                context,
                ref,
                sub,
                widget.selectedSubcategory,
                isRecent: isRecent,
              );
            }
          : null,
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
              text: sub.name,
              style: AppTextStyles.body(
                context,
                fontWeight: FontWeight.w500,
                color: AppColors.getText(context),
              ),
            ),
            if (sub.isArchived)
              TextSpan(
                text: ' (Archived)',
                style: AppTextStyles.body(
                  context,
                  color: AppColors.error,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddCustomTile(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.symmetric(
        horizontal: AppSizes.w8,
        vertical: AppSizes.h4,
      ),
      onTap: () {
        _showAddSubcategoryDialog(
          context,
          ref,
          category: widget.parentCategory,
          onAdded: (sub) {
            widget.selectedSubcategory.value = sub.id;
            if (context.mounted) {
              Navigator.pop(context);
            }
          },
          isIncome: widget.isIncome ?? false,
        );
      },
      leading: Icon(
        Icons.add_rounded,
        color: AppColors.getTextMuted(context),
        size: AppSizes.r20,
      ),
      title: Text(
        'Add Custom',
        style: AppTextStyles.body(context),
      ),
    );
  }

  void _showManageSubcategorySheet(
    BuildContext context,
    WidgetRef ref,
    SubcategoryModel sub,
    ValueNotifier<String> selectedSubcategory, {
    bool isRecent = false,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      builder: (bottomSheetContext) {
        return ModalActionSheet(
          children: [
            if (isRecent)
              ModalActionItem(
                icon: Icons.history_toggle_off_rounded,
                title: 'Remove from recents',
                onTap: () async {
                  Navigator.pop(bottomSheetContext);
                  await _hideFromRecents(sub);
                  if (context.mounted) {
                    AppToast.show(context, 'Removed from recents');
                  }
                },
              ),
            if (sub.isCustom && sub.name != 'General') ...[
              ModalActionItem(
                icon: Icons.edit_outlined,
                title: 'Edit subcategory',
                onTap: () {
                  Navigator.pop(bottomSheetContext);
                  _showRenameSubcategoryDialog(
                    context,
                    ref,
                    sub,
                    selectedSubcategory,
                  );
                },
              ),
              if (sub.isArchived)
                Consumer(
                  builder: (context, ref, _) {
                    return ModalActionItem(
                      icon: Icons.unarchive_outlined,
                      title: 'Unarchive subcategory',
                      onTap: () async {
                        final notifier = ref.read(
                          subcategoriesProvider.notifier,
                        );
                        Navigator.pop(bottomSheetContext);
                        await notifier.unarchiveSubcategory(sub.id);
                      },
                    );
                  },
                ),
              ModalActionItem(
                icon: Icons.delete_outline_rounded,
                title: 'Delete subcategory',
                isDestructive: true,
                onTap: () {
                  Navigator.pop(bottomSheetContext);
                  _showDeleteSubcategoryDialog(
                    context,
                    ref,
                    sub,
                    selectedSubcategory,
                  );
                },
              ),
            ],
          ],
        );
      },
    );
  }

  void _showRenameSubcategoryDialog(
    BuildContext context,
    WidgetRef ref,
    SubcategoryModel sub,
    ValueNotifier<String> selectedSubcategory,
  ) {
    final controller = TextEditingController(text: sub.name);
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
                              'Rename Subcategory',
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
                          maxLength: 20,
                          hintText: 'Enter new name',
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
                              child: PrimaryButton(
                                text: 'Save Subcategory',
                                isExpanded: true,
                                onPressed: () async {
                                  final newName = controller.text.trim();
                                  if (newName.isNotEmpty) {
                                    if (newName != sub.name) {
                                      await freshRef
                                          .read(subcategoriesProvider.notifier)
                                          .updateSubcategory(sub.id, newName);
                                    }
                                    if (modalContext.mounted) {
                                      Navigator.pop(modalContext);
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

  void _showDeleteSubcategoryDialog(
    BuildContext context,
    WidgetRef ref,
    SubcategoryModel sub,
    ValueNotifier<String> selectedSubcategory,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      isScrollControlled: true,
      builder: (modalContext) {
        return Consumer(
          builder: (_, freshRef, __) {
            final isDark = AppColors.isDark(modalContext);
            final transactionsAsync = freshRef.watch(transactionsProvider);
            final transactions = transactionsAsync.value ?? const [];
            final dependencies = transactions
                .where((t) => t.subcategory == sub.id)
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
                          dependencies > 0 && !sub.isArchived
                              ? 'Archive Subcategory?'
                              : 'Delete Subcategory?',
                          style: AppTextStyles.subHeading(
                            modalContext,
                          ).copyWith(fontWeight: FontWeight.bold),
                        ),
                    SizedBox(height: AppSizes.h8),
                    Text(
                      dependencies > 0 && !sub.isArchived
                          ? 'This subcategory is used in $dependencies transaction(s). It will be archived instead of deleted, keeping your transaction history intact. It will no longer appear in selection menus.'
                          : (dependencies > 0 && sub.isArchived
                                ? 'This archived subcategory is still used in $dependencies transaction(s) and cannot be permanently deleted. Please reassign those transactions first.'
                                : 'This will permanently delete the custom subcategory "${sub.name}". This action cannot be undone.'),
                      style: AppTextStyles.body(
                        modalContext,
                      ).copyWith(color: AppColors.getTextMuted(modalContext)),
                    ),
                    if (!(sub.isArchived && dependencies > 0)) ...[
                      SizedBox(height: AppSizes.h24),
                      Row(
                        children: [
                          Expanded(
                            child: PrimaryButton(
                              text: dependencies > 0 && !sub.isArchived
                                  ? 'Archive Subcategory'
                                  : 'Delete Subcategory',
                              isExpanded: true,
                              backgroundColor:
                                  dependencies > 0 && !sub.isArchived
                                  ? AppColors.primary
                                  : AppColors.error,
                              onPressed: () async {
                                if (dependencies > 0 && !sub.isArchived) {
                                  await freshRef
                                      .read(subcategoriesProvider.notifier)
                                      .archiveSubcategory(sub.id);
                                } else {
                                  await freshRef
                                      .read(subcategoriesProvider.notifier)
                                      .deleteSubcategory(sub.id);
                                }
                                if (selectedSubcategory.value == sub.id) {
                                  selectedSubcategory.value = 'General';
                                }
                                if (modalContext.mounted) {
                                  Navigator.pop(modalContext);
                                }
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

  void _showAddSubcategoryDialog(
    BuildContext context,
    WidgetRef ref, {
    required String category,
    required Function(SubcategoryModel) onAdded,
    bool isIncome = false,
  }) {
    final controller = TextEditingController();
    var isAdding = false;
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      isScrollControlled: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            return Consumer(
              builder: (consumerCtx, ref, child) {
                final isDark = AppColors.isDark(dialogCtx);
                return Padding(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.of(dialogCtx).viewInsets.bottom,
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
                              'Add New Subcategory',
                              style: AppTextStyles.subHeading(
                                dialogCtx,
                              ).copyWith(fontWeight: FontWeight.bold),
                            ),
                            SizedBox(height: AppSizes.h24),
                            AppTextField(
                              controller: controller,
                              autofocus: true,
                              maxLength: 20,
                              hintText: 'e.g. Netflix, Gym',
                              prefixIcon: Icon(
                                Icons.subdirectory_arrow_right_rounded,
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
                                      'Choose a name that helps you easily identify this subcategory.',
                                      style: AppTextStyles.body(
                                        dialogCtx,
                                        color: AppColors.getTextMuted(dialogCtx),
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
                                    text: 'Add Subcategory',
                                    isExpanded: true,
                                    isLoading: isAdding,
                                    onPressed: isAdding
                                        ? null
                                        : () async {
                                            final name = controller.text.trim();
                                            if (name.isEmpty) return;
                                            setDialogState(
                                              () => isAdding = true,
                                            );
                                            try {
                                              final newSub = await ref
                                                  .read(
                                                    subcategoriesProvider
                                                        .notifier,
                                                  )
                                                  .addSubcategory(
                                                    name,
                                                    category,
                                                    isIncome: isIncome,
                                                  );
                                              if (dialogCtx.mounted) {
                                                Navigator.pop(dialogCtx);
                                              }
                                              onAdded(newSub);
                                            } catch (e) {
                                              debugPrint(
                                                'Error adding subcategory: $e',
                                              );
                                              if (dialogCtx.mounted) {
                                                AppToast.show(
                                                  dialogCtx,
                                                  'Failed to add subcategory',
                                                  isError: true,
                                                );
                                              }
                                            } finally {
                                              if (dialogCtx.mounted) {
                                                setDialogState(
                                                  () => isAdding = false,
                                                );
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
      },
    );
  }
}
