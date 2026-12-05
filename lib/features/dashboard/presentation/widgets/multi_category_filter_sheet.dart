import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:smart_money_tracker/core/common/widgets/category_icon_widget.dart';
import 'package:smart_money_tracker/core/common/widgets/primary_button.dart';
import 'package:smart_money_tracker/core/constants/app_colors.dart';
import 'package:smart_money_tracker/core/constants/app_sizes.dart';
import 'package:smart_money_tracker/core/models/transaction_model.dart';
import 'package:smart_money_tracker/core/theme/app_text_styles.dart';
import 'package:smart_money_tracker/features/dashboard/presentation/notifiers/category_notifier.dart';
import 'package:smart_money_tracker/features/dashboard/presentation/providers/subcategory_provider.dart';

class MultiCategoryFilterSheet extends HookConsumerWidget {
  final Set<String> initialSelected;
  final ValueChanged<Set<String>> onApply;
  final bool? isIncome;

  const MultiCategoryFilterSheet({
    super.key,
    required this.initialSelected,
    required this.onApply,
    this.isIncome,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = AppColors.isDark(context);
    final categoriesAsync = ref.watch(categoriesProvider);
    final allCategories =
        categoriesAsync.value ?? CategoryNotifier.defaultCategories;

    final categories = allCategories
        .where((c) => isIncome == null || c.isIncome == isIncome)
        .toList();

    final selected = useState<Set<String>>(Set<String>.from(initialSelected));

    final allCategoryIds = categories.map((c) => c.id).toSet();
    final isAllSelected =
        selected.value.isNotEmpty &&
        allCategoryIds.every((id) => selected.value.contains(id));

    void toggleAll() {
      if (isAllSelected) {
        selected.value = {};
      } else {
        selected.value = Set<String>.from(allCategoryIds);
      }
    }

    void toggleCategory(String id) {
      final current = Set<String>.from(selected.value);
      if (current.contains(id)) {
        current.remove(id);
      } else {
        current.add(id);
      }
      selected.value = current;
    }

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.white,
        borderRadius: AppSizes.boxBorderRadius,
      ),
      padding: EdgeInsets.fromLTRB(
        AppSizes.w16,
        AppSizes.h12,
        AppSizes.w16,
        AppSizes.h16,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: AppSizes.w(48),
                height: AppSizes.h4,
                margin: EdgeInsets.only(bottom: AppSizes.h16),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.white.withOpacity(0.12)
                      : AppColors.black.withOpacity(0.08),
                  borderRadius: AppSizes.boxBorderRadius,
                ),
              ),
            ),

            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Filter Categories',
                  style: AppTextStyles.subHeading(
                    context,
                  ).copyWith(fontWeight: FontWeight.bold),
                ),
                Row(
                  children: [
                    TextButton(
                      onPressed: toggleAll,
                      child: Text(
                        isAllSelected ? 'Deselect All' : 'Select All',
                        style: AppTextStyles.body(
                          context,
                          color: AppColors.primary,
                        ).copyWith(fontWeight: FontWeight.bold),
                      ),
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
              ],
            ),
            SizedBox(height: AppSizes.h12),

            // Category Grid
            Flexible(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: AppSizes.w10,
                    mainAxisSpacing: AppSizes.h10,
                    childAspectRatio: 0.95,
                  ),
                  itemCount: categories.length,
                  itemBuilder: (context, index) {
                    final cat = categories[index];
                    final isCatSelected = selected.value.contains(cat.id);
                    final color = AppColors.getCategoryColor(cat.id);

                    return GestureDetector(
                      onTap: () => toggleCategory(cat.id),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: EdgeInsets.all(AppSizes.r8),
                        decoration: BoxDecoration(
                          color: isCatSelected
                              ? color.withOpacity(isDark ? 0.22 : 0.12)
                              : (isDark
                                    ? AppColors.surfaceContainerDark
                                    : AppColors.surfaceLight),
                          borderRadius: AppSizes.boxBorderRadius,
                          border: Border.all(
                            color: isCatSelected
                                ? color
                                : (isDark
                                      ? AppColors.white.withOpacity(0.06)
                                      : AppColors.black.withOpacity(0.06)),
                            width: isCatSelected ? 2 : 1,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  width: AppSizes.r(40),
                                  height: AppSizes.r(40),
                                  decoration: BoxDecoration(
                                    color: color,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Center(
                                    child: CategoryIconWidget(
                                      categoryName: cat.name,
                                      emoji: cat.emoji,
                                      color: Colors.white,
                                      size: AppSizes.r20,
                                    ),
                                  ),
                                ),
                                if (isCatSelected)
                                  Positioned(
                                    top: -4,
                                    right: -4,
                                    child: Container(
                                      padding: const EdgeInsets.all(2),
                                      decoration: BoxDecoration(
                                        color: color,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: isDark
                                              ? AppColors.surfaceDark
                                              : AppColors.white,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.check_rounded,
                                        color: Colors.white,
                                        size: 12,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            SizedBox(height: AppSizes.h8),
                            Text(
                              cat.name,
                              style:
                                  AppTextStyles.body(
                                    context,
                                    color: isCatSelected
                                        ? (isDark
                                              ? Colors.white
                                              : Colors.black87)
                                        : AppColors.getText(context),
                                    fontSize: 12,
                                  ).copyWith(
                                    fontWeight: isCatSelected
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                  ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            SizedBox(height: AppSizes.h16),

            // Apply button
            PrimaryButton(
              text: selected.value.isEmpty
                  ? 'All Categories'
                  : 'Apply (${selected.value.length})',
              onPressed: () {
                onApply(selected.value);
                Navigator.pop(context);
              },
            ),
          ],
        ),
      ),
    );
  }
}
