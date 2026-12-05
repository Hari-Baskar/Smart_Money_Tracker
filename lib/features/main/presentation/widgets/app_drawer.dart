import 'package:smart_money_tracker/core/constants/app_sizes.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:smart_money_tracker/core/constants/app_colors.dart';
import 'dart:ui' as ui;
import 'package:share_plus/share_plus.dart';
import 'package:smart_money_tracker/core/theme/app_text_styles.dart';
import 'package:smart_money_tracker/features/auth/presentation/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:smart_money_tracker/core/constants/app_strings.dart';
import 'package:smart_money_tracker/core/constants/app_routes.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:smart_money_tracker/core/utils/app_toast.dart';
import 'package:smart_money_tracker/core/services/analytics_service.dart';
import 'package:smart_money_tracker/core/constants/app_toast_messages.dart';
import 'package:smart_money_tracker/core/services/app_review_service.dart';

class AppDrawer extends HookConsumerWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userProfileAsync = ref.watch(userProfileProvider);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: AppColors.transparent,
        statusBarIconBrightness:
            Brightness.light, // White status bar icons on dark green header
        statusBarBrightness: Brightness.dark, // iOS status bar text style
        systemNavigationBarColor: AppColors.transparent,
        systemNavigationBarIconBrightness: AppColors.isDark(context)
            ? Brightness.light
            : Brightness.dark,
      ),
      child: Drawer(
        width: AppSizes.drawerWidth,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.only(
            topRight: Radius.circular(AppSizes.boxRadius),
            bottomRight: Radius.circular(AppSizes.boxRadius),
          ),
        ),
        child: Column(
          children: [
            // Header - Space Saving, Compact, and Premium Design
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(
                AppSizes.w16,
                MediaQuery.of(context).padding.top + AppSizes.h16,
                AppSizes.w16,
                AppSizes.h16,
              ),
              color: AppColors.primary,
              child: () {
                final profile = userProfileAsync.value;

                if (profile != null) {
                  final isAnonymous = profile['isAnonymous'] == 'true';
                  if (isAnonymous) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: AppSizes.r24,
                              backgroundColor: AppColors.white.withOpacity(0.2),
                              backgroundImage:
                                  profile['photoUrl'] != null &&
                                      profile['photoUrl']!.isNotEmpty
                                  ? NetworkImage(profile['photoUrl']!)
                                  : null,
                              child:
                                  profile['photoUrl'] == null ||
                                      profile['photoUrl']!.isEmpty
                                  ? Icon(
                                      Icons.person_outline_rounded,
                                      size: AppSizes.h24,
                                      color: AppColors.white,
                                    )
                                  : null,
                            ),
                            SizedBox(width: AppSizes.w12),
                            Expanded(
                              child: Text(
                                profile['name'] != null &&
                                        profile['name']!.isNotEmpty
                                    ? profile['name']!
                                    : 'Guest User',
                                style: AppTextStyles.heading(
                                  context,
                                  color: AppColors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: AppSizes.h12),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: AppSizes.w12,
                            vertical: AppSizes.h8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.white.withOpacity(0.12),
                            borderRadius: AppSizes.cardBorderRadius,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Link account to save permanently',
                                  style: AppTextStyles.small(
                                    context,
                                    color: AppColors.white,
                                  ),
                                ),
                              ),
                              SizedBox(width: AppSizes.w8),
                              ElevatedButton(
                                onPressed: () async {
                                  // 1. Show a beautiful, non-dismissible loading dialog
                                  showDialog(
                                    context: context,
                                    barrierDismissible: false,
                                    builder: (context) => PopScope(
                                      canPop: false,
                                      child: Dialog(
                                        backgroundColor: Theme.of(
                                          context,
                                        ).colorScheme.surface,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            AppSizes.r20,
                                          ),
                                        ),
                                        child: Padding(
                                          padding: EdgeInsets.symmetric(
                                            vertical: AppSizes.h32,
                                            horizontal: AppSizes.w24,
                                          ),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const CircularProgressIndicator(
                                                color: AppColors.primary,
                                                strokeWidth: 3,
                                              ),
                                              SizedBox(height: AppSizes.h24),
                                              Text(
                                                'Linking Account',
                                                style: AppTextStyles.heading(
                                                  context,
                                                ),
                                              ),
                                              SizedBox(height: AppSizes.h8),
                                              Text(
                                                'Securing and syncing your data safely...',
                                                style: AppTextStyles.small(
                                                  context,
                                                  color: AppColors.getTextMuted(
                                                    context,
                                                  ),
                                                ),
                                                textAlign: TextAlign.center,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  );

                                  try {
                                    final success = await ref
                                        .read(authNotifierProvider.notifier)
                                        .linkWithGoogle();

                                    if (context.mounted) {
                                      // 2. Dismiss loading dialog
                                      Navigator.pop(context);

                                      if (success) {
                                        AppToast.show(
                                          context,
                                          'Account linked successfully!',
                                        );
                                        Navigator.pop(context); // Close Drawer
                                      }
                                    }
                                  } on FirebaseAuthException catch (e) {
                                    if (context.mounted) {
                                      // Dismiss loading dialog
                                      Navigator.pop(context);

                                      if (e.code ==
                                          'credential-already-in-use') {
                                        AppToast.show(
                                          context,
                                          'This Google account is already linked to another user.',
                                          isError: true,
                                        );
                                      } else {
                                        AppToast.show(
                                          context,
                                          e.message ??
                                              'Failed to link account.',
                                          isError: true,
                                        );
                                      }
                                    }
                                  } catch (e) {
                                    if (context.mounted) {
                                      // Dismiss loading dialog
                                      Navigator.pop(context);

                                      AppToast.show(
                                        context,
                                        'Failed to link account',
                                        isError: true,
                                      );
                                    }
                                  }
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.white,
                                  foregroundColor: AppColors.primary,
                                  elevation: 0,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: AppSizes.w12,
                                    vertical: AppSizes.h4,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppSizes.r12,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.link, size: 12.sp),
                                    SizedBox(width: AppSizes.w4),
                                    Text(
                                      'Link',
                                      style: AppTextStyles.body(
                                        context,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  }

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      CircleAvatar(
                        radius: AppSizes.r24,
                        backgroundColor: AppColors.white.withOpacity(0.2),
                        backgroundImage: profile['photoUrl'] != null
                            ? NetworkImage(profile['photoUrl']!)
                            : null,
                        child: profile['photoUrl'] == null
                            ? Icon(
                                Icons.person_rounded,
                                size: AppSizes.h24,
                                color: AppColors.white,
                              )
                            : null,
                      ),
                      SizedBox(height: AppSizes.h8),
                      Text(
                        profile['name'] ?? 'User',
                        style: AppTextStyles.heading(
                          context,
                          color: AppColors.white,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (profile['email'] != null) ...[
                        SizedBox(height: AppSizes.h2),
                        Text(
                          profile['email']!,
                          style: AppTextStyles.small(
                            context,
                            fontWeight: FontWeight.w400,
                            color: AppColors.white.withOpacity(0.9),
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  );
                }

                if (userProfileAsync.isLoading) {
                  return const SizedBox(
                    height: 48,
                    child: Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          color: AppColors.white,
                          strokeWidth: 2,
                        ),
                      ),
                    ),
                  );
                }

                return SizedBox(
                  height: 48,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: AppColors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Error loading profile',
                        style: AppTextStyles.small(
                          context,
                          color: AppColors.white,
                        ),
                      ),
                    ],
                  ),
                );
              }(),
            ),

            // Menu Items - Matches Image List
            Expanded(
              child: ListView(
                padding: EdgeInsets.symmetric(vertical: AppSizes.h8),
                children: [
                  // Section 1: Budgets, Manage Transactions, Edit Profile, Settings
                  _buildSimpleTile(
                    context,
                    icon: Icons.savings_outlined,
                    title: 'Budgets',
                    onTap: () {
                      Navigator.pop(context);
                      context.push(AppRoutes.budgets);
                    },
                  ),
                  _buildSimpleTile(
                    context,
                    icon: Icons.archive_outlined,
                    title: 'Manage Transactions',
                    onTap: () {
                      Navigator.pop(context);
                      context.push(AppRoutes.ignoredTransactions);
                    },
                  ),
                  _buildSimpleTile(
                    context,
                    icon: Icons.edit_outlined,
                    title: 'Edit Profile',
                    onTap: () {
                      Navigator.pop(context);
                      context.push(AppRoutes.editProfile);
                    },
                  ),
                  _buildSimpleTile(
                    context,
                    icon: Icons.settings_outlined,
                    title: 'Settings',
                    onTap: () {
                      Navigator.pop(context);
                      context.push(AppRoutes.settings);
                    },
                  ),
                  Divider(height: AppSizes.h16, thickness: AppSizes.tDivider),

                  // Section 2: Report a Bug, Share App, Rate App
                  _buildSimpleTile(
                    context,
                    icon: Icons.bug_report_outlined,
                    title: 'Report a Bug',
                    onTap: () {
                      Navigator.pop(context);
                      context.push(AppRoutes.reportBug);
                    },
                  ),
                  _buildSimpleTile(
                    context,
                    icon: Icons.share_rounded,
                    title: 'Share App',
                    onTap: () {
                      Navigator.pop(context);
                      _shareApp(context);
                    },
                  ),
                  _buildSimpleTile(
                    context,
                    icon: Icons.star_outline_rounded,
                    title: 'Rate App',
                    onTap: () {
                      Navigator.pop(context);
                      AppReviewService().requestManualReview();
                    },
                  ),
                  Divider(height: AppSizes.h16, thickness: AppSizes.tDivider),

                  // Section: Other Products
                  _buildSimpleTile(
                    context,
                    icon: Icons.apps_rounded,
                    title: 'Other Products',
                    onTap: () {
                      Navigator.pop(context);
                      context.push(AppRoutes.otherProducts);
                    },
                  ),
                  Divider(height: AppSizes.h16, thickness: AppSizes.tDivider),

                  // Section 3: About, Privacy Policy, Terms & Conditions
                  _buildSimpleTile(
                    context,
                    icon: Icons.info_outline_rounded,
                    title: 'About',
                    onTap: () async {
                      final packageInfo = await PackageInfo.fromPlatform();
                      if (!context.mounted) return;
                      _navigateToDetail(
                        context,
                        'About',
                        AppStrings.getAboutContent(packageInfo.version),
                      );
                    },
                  ),
                  _buildSimpleTile(
                    context,
                    icon: Icons.verified_user_outlined,
                    title: 'Privacy Policy',
                    onTap: () => _navigateToDetail(
                      context,
                      'Privacy Policy',
                      AppStrings.privacyPolicyContent,
                    ),
                  ),
                  _buildSimpleTile(
                    context,
                    icon: Icons.description_outlined,
                    title: 'Terms & Conditions',
                    onTap: () => _navigateToDetail(
                      context,
                      'Terms & Conditions',
                      AppStrings.termsAndConditionsContent,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSimpleTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    Color? color,
    Widget? trailing,
  }) {
    return ListTile(
      dense: true,
      minLeadingWidth: 0,
      horizontalTitleGap: AppSizes.w12,
      onTap: onTap,
      leading: Icon(
        icon,
        size: AppSizes.r20,
        color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      title: Text(title, style: AppTextStyles.body(context, color: color)),
      trailing: trailing,
    );
  }

  void _navigateToDetail(BuildContext context, String title, String content) {
    context.push(
      AppRoutes.settingsDetail,
      extra: {'title': title, 'content': content},
    );
  }

  Future<void> _shareApp(BuildContext context) async {
    const String shareText =
        'Take control of your money with ${AppStrings.baseAppName}! 💸✨\n\n'
        '${AppStrings.baseAppName} automatically tracks your bank & UPI transactions from SMS, categorizes them effortlessly, and provides smart transaction analysis to help you understand your spending patterns. 📱⚡\n\n'
        '⚡ Automatic transaction tracking from SMS\n'
        '📊 Smart transaction analysis & insights\n'
        '🏷️ Instant smart categorization\n\n'
        'Download ${AppStrings.baseAppName} on Google Play:\n'
        'https://play.google.com/store/apps/details?id=com.smart_money_tracker';

    AnalyticsService.logEvent('share_app');

    try {
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/finzo_icon_white.png');

      if (!await file.exists()) {
        // Load the icon and add a white background
        final byteData = await rootBundle.load('assets/images/app_icon2.png');
        final codec = await ui.instantiateImageCodec(
          byteData.buffer.asUint8List(),
        );
        final frameInfo = await codec.getNextFrame();
        final image = frameInfo.image;

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        final bgPaint = Paint()..color = AppColors.white;

        canvas.drawRect(
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          bgPaint,
        );
        canvas.drawImage(image, Offset.zero, Paint());

        final picture = recorder.endRecording();
        final img = await picture.toImage(image.width, image.height);
        final pngBytes = await img.toByteData(format: ui.ImageByteFormat.png);
        final finalBytes = pngBytes!.buffer.asUint8List();

        // Save to temporary directory
        await file.writeAsBytes(finalBytes);
      }

      await Share.shareXFiles(
        [XFile(file.path)],
        text: shareText,
        subject: 'Manage your money with ${AppStrings.baseAppName}!',
      );
    } catch (e) {
      debugPrint('Error sharing app: $e');
      if (context.mounted) {
        AppToast.show(context, AppToastMessages.shareFailed, isError: true);
      }
    }
  }
}
