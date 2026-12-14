typedef InsuranceComparisonInputs = ({
  bool floater,
  int? age,
  int? adults,
  int? children,
  int? budget,
  Map<String, int> quotes,
});

class InsurancePlan {
  const InsurancePlan({
    required this.name,
    required this.insurer,
    required this.minAge,
    this.maxAge,
    this.maxFloaterAdults = 0,
    this.maxFloaterChildren = 0,
    required this.note,
    required this.productUrl,
    required this.termsUrl,
    required this.uin,
    this.publishedPremium,
  });

  final String name, insurer, note, productUrl, termsUrl, uin;
  final int minAge, maxFloaterAdults, maxFloaterChildren;
  final int? maxAge;
  final String? publishedPremium;

  bool matches({
    required int adultAge,
    required int adults,
    required int children,
    required bool floater,
  }) {
    if (adultAge < minAge || (maxAge != null && adultAge > maxAge!)) {
      return false;
    }
    return !floater ||
        (adults <= maxFloaterAdults && children <= maxFloaterChildren);
  }
}

const insurancePlans = [
  InsurancePlan(
    name: 'Senior Citizens Red Carpet',
    insurer: 'Star Health',
    minAge: 60,
    maxAge: 75,
    note: 'Individual entry ages 60–75. Review co-payment, room limits and the 12-month wait for pre-existing conditions.',
    productUrl: 'https://www.starhealth.in/health-insurance/health-insurance-for-senior-citizens/',
    termsUrl: 'https://d28c6jni2fmamz.cloudfront.net/Prospectus_Senior_Citizens_Red_Carpet_Policy_V_11_ed34026052.pdf#page=21',
    publishedPremium: 'Published base premium: ₹22,347 for one adult, one year and ₹5 lakh cover, before tax or individual adjustments.',
    uin: 'SHAHLIP26041V082526',
  ),
  InsurancePlan(
    name: 'Care Supreme Senior',
    insurer: 'Care Health Insurance',
    minAge: 61,
    note: 'Individual entry from age 61. The published waiting period for pre-existing conditions is 36 months.',
    productUrl: 'https://www.careinsurance.com/product/care-supreme-senior',
    termsUrl: 'https://www.careinsurance.com/other-downloads.html',
    uin: 'CHIHLIP25047V022425',
  ),
  InsurancePlan(
    name: 'Care Supreme',
    insurer: 'Care Health Insurance',
    minAge: 18,
    maxAge: 99,
    maxFloaterAdults: 2,
    maxFloaterChildren: 2,
    note: 'Family floater for up to 2 adults and 2 dependent children. The published waiting period for pre-existing conditions is 36 months.',
    productUrl: 'https://www.careinsurance.com/product/care-supreme',
    termsUrl: 'https://www.careinsurance.com/other-downloads.html',
    uin: 'CHIHLIP25047V022425',
  ),
  InsurancePlan(
    name: 'my: Optima Secure',
    insurer: 'HDFC ERGO',
    minAge: 18,
    maxFloaterAdults: 4,
    maxFloaterChildren: 6,
    note: 'Family floater for up to 4 eligible adults and 6 dependent children. Check the variant’s room limits, waiting periods and restoration rules.',
    productUrl: 'https://www.hdfcergo.com/health-insurance/optima-secure',
    termsUrl: 'https://customer-portal-assets.hdfcergo.com/documents/Prospectus_myOptimaSecure-81493430264.pdf',
    uin: 'HDFHLIP26058V082526',
  ),
];
