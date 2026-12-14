import 'dart:convert';

import '../core/util/dates.dart';
import '../models/insurance_policy.dart';

/// `initializeInsuranceAndSavings()` part 1 (DataStore.swift:1547-1616), verbatim demo data.
List<HealthInsurancePolicy> seedInsurancePolicies(DateTime now) => [
  HealthInsurancePolicy(
    insurerName: 'Star Health & Allied Insurance',
    policyNumber: 'SH-COMP-2026-992144',
    planName: 'Family Health Optima Comprehensive',
    policyHolderName: 'Ayush Sharma',
    sumInsured: '₹15,00,000',
    remainingBalance: '₹14,20,000',
    validFrom: addMonths(now, -3),
    validTill: addMonths(now, 9),
    tpaName: 'Medi Assist TPA Services Ltd',
    tpaIdNumber: 'MA-77401928-A',
    cashlessHelpline: '1800 425 2255',
    networkHospitalsCount: 14200,
    coveredMembers: ['Ayush (Self)', 'Rohan (Father)', 'Sunita (Mother)'],
    roomRentLimit: 'Single Private A/C Room (No Sub-limit)',
    preHospitalizationDays: 60,
    postHospitalizationDays: 90,
    copayPercentage: '0% (Zero Copayment)',
    cardColorHex: '0284C7',
    isEmergencyCashlessActive: true,
  ),
  HealthInsurancePolicy(
    insurerName: 'HDFC ERGO General Insurance',
    policyNumber: 'HD-SEC-8820194-01',
    planName: 'Optima Secure 4X Coverage',
    policyHolderName: 'Ayush Sharma',
    sumInsured: '₹25,00,000',
    remainingBalance: '₹25,00,000',
    validFrom: addMonths(now, -1),
    validTill: addMonths(now, 11),
    tpaName: 'HDFC ERGO In-House Cashless Desk',
    tpaIdNumber: 'HE-9012481',
    cashlessHelpline: '022 6234 6234',
    networkHospitalsCount: 13000,
    coveredMembers: ['Ayush (Self)', 'Priya (Spouse)'],
    roomRentLimit: 'Any Room Category Up to Suite',
    preHospitalizationDays: 60,
    postHospitalizationDays: 180,
    copayPercentage: '0% (Zero Copayment)',
    cardColorHex: '7C3AED',
    isEmergencyCashlessActive: true,
  ),
  HealthInsurancePolicy(
    insurerName: 'Ayushman Bharat PM-JAY',
    policyNumber: 'AB-PMJAY-9102-4412-88',
    planName: 'Pradhan Mantri Jan Arogya Yojana',
    policyHolderName: 'Ayush Sharma',
    sumInsured: '₹5,00,000',
    remainingBalance: '₹5,00,000',
    validFrom: addMonths(now, -12), // .year, value: -1
    validTill: addMonths(now, 24), // .year, value: 2
    tpaName: 'National Health Authority (NHA)',
    tpaIdNumber: 'ABHA-9912048',
    cashlessHelpline: '14555',
    networkHospitalsCount: 28500,
    coveredMembers: ['All Enrolled Family Beneficiaries'],
    roomRentLimit: 'General & Semi-Private Ward (Govt & Empanelled)',
    preHospitalizationDays: 3,
    postHospitalizationDays: 15,
    copayPercentage: '0% (100% Free Treatment)',
    cardColorHex: '059669',
    isEmergencyCashlessActive: true,
  ),
];

String insuranceDemoFingerprint(HealthInsurancePolicy policy) => jsonEncode(
  policy.toJson()
    ..remove('id')
    ..remove('validFrom')
    ..remove('validTill'),
);
