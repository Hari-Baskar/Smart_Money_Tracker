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
import 'package:smart_money_tracker/features/dashboard/presentation/notifiers/subcategory_notifier.dart';
import 'package:smart_money_tracker/features/dashboard/presentation/providers/subcategory_provider.dart';

class MultiSubcategoryFilterSheet extends HookConsumerWidget {
  final Set<String> selectedCategories;
  final Set<String> initialSelected;
  final ValueChanged<Set<String>> onApply;
  final bool? isIncome;

  const MultiSubcategoryFilterSheet({
    super.key,
    required this.selectedCategories,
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

    final subcategoriesAsync = ref.watch(subcategoriesProvider);
    final allSubcategories =
        subcategoriesAsync.value ?? SubcategoryNotifier.defaultSubcategories;

    // Filter categories by isIncome & selectedCategories
    final relevantCategories = allCategories.where((c) {
      if (isIncome != null && c.isIncome != isIncome) return false;
      if (selectedCategories.isNotEmpty &&
          !selectedCategories.contains(c.id) &&
          !selectedCategories.contains(c.name)) {
        return false;
      }
      return true;
    }).toList();

    // Map parent categories to their subcategories
    final Map<CategoryModel, List<SubcategoryModel>> grouped = {};
    final Set<String> allAvailableSubKeys = {};

    String getSubKey(CategoryModel cat, SubcategoryModel sub) => '${cat.id}:${sub.id}';

    for (final cat in relevantCategories) {
      final subs = allSubcategories.where((s) {
        if (isIncome != null && s.isIncome != isIncome) return false;
        return s.parentCategoryId.toLowerCase() == cat.id.toLowerCase() ||
            s.parentCategoryId.toLowerCase() == cat.name.toLowerCase();
      }).toList();

      if (subs.isNotEmpty) {
        grouped[cat] = subs;
        for (final s in subs) {
          allAvailableSubKeys.add(getSubKey(cat, s));
        }
      }
    }

    final initialKeys = <String>{};
    for (final item in initialSelected) {
      if (item.contains(':')) {
        if (allAvailableSubKeys.contains(item)) {
          initialKeys.add(item);
        }
      } else {
        for (final entry in grouped.entries) {
          for (final sub in entry.value) {
            if (sub.id.toLowerCase() == item.toLowerCase() ||
                sub.name.toLowerCase() == item.toLowerCase()) {
              initialKeys.add(getSubKey(entry.key, sub));
            }
          }
        }
      }
    }

    final selected = useState<Set<String>>(initialKeys);

    final isAllSelected =
        selected.value.isNotEmpty &&
        allAvailableSubKeys.every((id) => selected.value.contains(id));

    void toggleAll() {
      if (isAllSelected) {
        selected.value = {};
      } else {
        selected.value = Set<String>.from(allAvailableSubKeys);
      }
    }

    void toggleSubcategory(String key) {
      final current = Set<String>.from(selected.value);
      if (current.contains(key)) {
        current.remove(key);
      } else {
        current.add(key);
      }
      selected.value = current;
    }

    void toggleCategoryGroup(CategoryModel cat, List<SubcategoryModel> subs) {
      final subKeys = subs.map((s) => getSubKey(cat, s)).toSet();
      final current = Set<String>.from(selected.value);
      final hasAll = subKeys.every(current.contains);

      if (hasAll) {
        current.removeAll(subKeys);
      } else {
        current.addAll(subKeys);
      }
      selected.value = current;
    }

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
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
                'Filter Subcategories',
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
          SizedBox(height: AppSizes.h8),

          // Grouped Subcategories List
          if (grouped.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: AppSizes.h32),
              child: Center(
                child: Text(
                  'No subcategories found for selected categories',
                  style: AppTextStyles.body(
                    context,
                    color: AppColors.getTextMuted(context),
                  ),
                ),
              ),
            )
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                physics: const BouncingScrollPhysics(),
                itemCount: grouped.keys.length,
                itemBuilder: (context, index) {
                  final cat = grouped.keys.elementAt(index);
                  final subs = grouped[cat]!;
                  final catColor = AppColors.getCategoryColor(cat.id);
                  final subKeys = subs.map((s) => getSubKey(cat, s)).toSet();
                  final hasAllInCat =
                      subKeys.isNotEmpty &&
                      subKeys.every(selected.value.contains);

                  return Padding(
                    padding: EdgeInsets.only(bottom: AppSizes.h16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Category Header
                        InkWell(
                          onTap: () => toggleCategoryGroup(cat, subs),
                          borderRadius: BorderRadius.circular(AppSizes.r8),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: AppSizes.h6,
                              horizontal: AppSizes.w4,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: AppSizes.r(24),
                                  height: AppSizes.r(24),
                                  decoration: BoxDecoration(
                                    color: catColor,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Center(
                                    child: CategoryIconWidget(
                                      categoryName: cat.name,
                                      emoji: cat.emoji,
                                      color: Colors.white,
                                      size: AppSizes.r12,
                                    ),
                                  ),
                                ),
                                SizedBox(width: AppSizes.w8),
                                Expanded(
                                  child: Text(
                                    cat.name,
                                    style: AppTextStyles.body(context).copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: isDark
                                          ? Colors.white
                                          : Colors.black87,
                                    ),
                                  ),
                                ),
                                Text(
                                  hasAllInCat ? 'Deselect' : 'Select All',
                                  style: AppTextStyles.body(
                                    context,
                                    color: AppColors.primary,
                                  ).copyWith(fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(height: AppSizes.h6),

                        // Subcategory Grid
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: AppSizes.w8,
                            mainAxisSpacing: AppSizes.h8,
                            childAspectRatio: 3.4,
                          ),
                          itemCount: subs.length,
                          itemBuilder: (context, subIdx) {
                            final sub = subs[subIdx];
                            final subKey = getSubKey(cat, sub);
                            final isSubSelected = selected.value.contains(
                              subKey,
                            );

                            return InkWell(
                              onTap: () => toggleSubcategory(subKey),
                              borderRadius: BorderRadius.circular(
                                AppSizes.r12,
                              ),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                padding: EdgeInsets.symmetric(
                                  horizontal: AppSizes.w10,
                                  vertical: AppSizes.h8,
                                ),
                                decoration: BoxDecoration(
                                  color: isSubSelected
                                      ? catColor.withOpacity(
                                          isDark ? 0.25 : 0.15,
                                        )
                                      : (isDark
                                          ? AppColors.surfaceContainerDark
                                          : AppColors.surfaceLight),
                                  borderRadius: BorderRadius.circular(
                                    AppSizes.r12,
                                  ),
                                  border: Border.all(
                                    color: isSubSelected
                                        ? catColor
                                        : (isDark
                                            ? AppColors.white.withOpacity(0.08)
                                            : AppColors.black.withOpacity(0.08)),
                                    width: isSubSelected ? 1.5 : 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      isSubSelected
                                          ? Icons.check_circle_rounded
                                          : Icons.circle_outlined,
                                      color: isSubSelected
                                          ? catColor
                                          : AppColors.getTextMuted(context)
                                              .withOpacity(0.6),
                                      size: AppSizes.r16,
                                    ),
                                    SizedBox(width: AppSizes.w8),
                                    Expanded(
                                      child: Text(
                                        sub.name,
                                        style: AppTextStyles.body(
                                          context,
                                          color: isSubSelected
                                              ? (isDark
                                                  ? Colors.white
                                                  : Colors.black87)
                                              : AppColors.getText(context),
                                          fontSize: 12,
                                        ).copyWith(
                                          fontWeight: isSubSelected
                                              ? FontWeight.bold
                                              : FontWeight.w500,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          SizedBox(height: AppSizes.h16),

          // Apply button
          PrimaryButton(
            text: selected.value.isEmpty
                ? 'All Subcategories'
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
