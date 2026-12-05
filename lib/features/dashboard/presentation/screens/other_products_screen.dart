import 'package:flutter/material.dart';
import 'package:smart_money_tracker/core/common/widgets/banner_ad_widget.dart';
import 'package:smart_money_tracker/core/constants/app_colors.dart';
import 'package:smart_money_tracker/core/constants/app_sizes.dart';
import 'package:smart_money_tracker/core/services/analytics_service.dart';
import 'package:smart_money_tracker/core/theme/app_text_styles.dart';
import 'package:smart_money_tracker/core/utils/app_toast.dart';
import 'package:url_launcher/url_launcher.dart';

class OtherProductsScreen extends StatefulWidget {
  const OtherProductsScreen({super.key});

  @override
  State<OtherProductsScreen> createState() => _OtherProductsScreenState();
}

class _OtherProductsScreenState extends State<OtherProductsScreen> {
  static const String _blinkPlayStoreUrl =
      'https://play.google.com/store/apps/details?id=com.lifebricks.blink';

  @override
  void initState() {
    super.initState();
    AnalyticsService.logScreenView('OtherProductsScreen');
  }

  Future<void> _openPlayStore() async {
    AnalyticsService.logEvent(
      'open_other_product',
      parameters: {'app': 'blink'},
    );
    final uri = Uri.parse(_blinkPlayStoreUrl);
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        AppToast.show(context, 'Could not open Play Store', isError: true);
      }
    } catch (e) {
      debugPrint('Could not launch Play Store: $e');
      if (mounted) {
        AppToast.show(context, 'Could not open Play Store', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final neutralColor = isDark
        ? const Color(0xFFB0B0B0)
        : const Color(0xFF475569);
    final headingColor = isDark
        ? const Color(0xFFD6D6D6)
        : const Color(0xFF2C3E50);
    final cardBg = AppColors.getSurface(context);
    final borderColor = isDark
        ? const Color(0xFF383838)
        : const Color(0xFFE2E8F0);
    const accentColor = AppColors.success;

    return Scaffold(
      backgroundColor: AppColors.getBackground(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_rounded,
            color: headingColor,
            size: AppSizes.r20,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('Other Products', style: AppTextStyles.subHeading(context)),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: AppSizes.w20,
            vertical: AppSizes.h16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Product Card: Blink (Eye Rest & Digital Wellbeing)
              Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: borderColor),
                ),
                padding: EdgeInsets.all(AppSizes.r20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.asset(
                            'assets/images/blink_icon.png',
                            width: 56,
                            height: 56,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                color: accentColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(
                                Icons.visibility_rounded,
                                size: 28,
                                color: accentColor,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: AppSizes.w12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Blink',
                                style: AppTextStyles.subHeading(
                                  context,
                                  fontWeight: FontWeight.w700,
                                  color: headingColor,
                                ),
                              ),
                              SizedBox(height: AppSizes.h4),
                              Text(
                                'Eye Rest & Digital Wellbeing',
                                style: AppTextStyles.small(
                                  context,
                                  color: neutralColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: AppSizes.h16),

                    Text(
                      'Personal digital wellbeing & eye rest reminder companion that tracks continuous screen time, monitors daily screen limits with a 24-hour app usage timeline, and gently reminds you to take 20-20-20 eye breaks — 100% private and stored on-device.',
                      style: AppTextStyles.body(
                        context,
                        color: neutralColor,
                      ).copyWith(height: 1.5),
                    ),
                    SizedBox(height: AppSizes.h16),

                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: _openPlayStore,
                        style: TextButton.styleFrom(
                          foregroundColor: accentColor,
                          padding: EdgeInsets.zero,
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: Icon(
                          Icons.open_in_new_rounded,
                          size: 14,
                          color: accentColor,
                        ),
                        label: Text(
                          'View in Play Store',
                          style: AppTextStyles.small(
                            context,
                            color: accentColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: AppSizes.h20),
              const BannerAdWidget(),
            ],
          ),
        ),
      ),
    );
  }
}
