/// Every role and department on a medical team, grouped by part of the
/// practice. Sizes vary a lot (a small clinic vs a hospital department vs a
/// home-health agency), so the owner checks only the ones on their team, and
/// only those show anywhere on that team. Anything missing can be added by
/// the person joining.
class TradeGroup {
  final String phase;
  final List<String> trades;
  const TradeGroup(this.phase, this.trades);
}

const kTradeGroups = <TradeGroup>[
  TradeGroup('Leadership & Administration', [
    'Practice Owner / Administrator', 'Medical Director',
    'Director of Nursing', 'Clinic Manager', 'Office Manager',
    'Operations Manager', 'Human Resources', 'Compliance / Privacy Officer',
    'Quality & Safety', 'Infection Control', 'Credentialing',
  ]),
  TradeGroup('Physicians & Providers', [
    'Primary Care Physician', 'Hospitalist', 'Specialist Physician',
    'Surgeon', 'Anesthesiologist', 'Radiologist', 'Pathologist',
    'Pediatrician', 'OB/GYN', 'Cardiologist', 'Orthopedist',
    'Nurse Practitioner', 'Physician Assistant', 'Nurse Midwife',
    'Resident / Fellow',
  ]),
  TradeGroup('Nursing', [
    'Charge Nurse', 'Registered Nurse (RN)', 'Licensed Practical Nurse (LPN/LVN)',
    'Nurse Manager', 'Nurse Educator', 'Case Manager / Care Coordinator',
    'Triage Nurse', 'Float Pool Nurse', 'Certified Nursing Assistant (CNA)',
    'Patient Care Technician', 'Medical Assistant',
  ]),
  TradeGroup('Emergency & Critical Care', [
    'Emergency Physician', 'ER Nurse', 'ICU Nurse', 'Paramedic', 'EMT',
    'Rapid Response Team', 'Respiratory Therapist', 'Trauma Coordinator',
    'Transport / Ambulance', 'Flight Crew',
  ]),
  TradeGroup('Surgical & Procedural', [
    'Operating Room Nurse', 'Scrub Tech', 'Surgical First Assistant',
    'Anesthesia Tech', 'PACU Nurse', 'Sterile Processing',
    'Endoscopy / GI Lab', 'Cath Lab', 'Dialysis',
  ]),
  TradeGroup('Diagnostics & Imaging', [
    'Radiology Tech (X-ray)', 'CT Tech', 'MRI Tech', 'Ultrasound / Sonographer',
    'Mammography', 'Nuclear Medicine', 'Cardiology Tech (EKG/Echo)',
    'Neurodiagnostics (EEG)', 'Sleep Lab',
  ]),
  TradeGroup('Lab & Pharmacy', [
    'Lab Manager', 'Medical Lab Technologist', 'Phlebotomist',
    'Pathology Assistant', 'Pharmacist', 'Pharmacy Technician',
    'Infusion Pharmacy', 'Medical Supply / Central Supply',
  ]),
  TradeGroup('Therapy & Rehab', [
    'Physical Therapist', 'Physical Therapy Assistant',
    'Occupational Therapist', 'Speech-Language Pathologist',
    'Chiropractor', 'Athletic Trainer', 'Dietitian / Nutritionist',
    'Wound Care', 'Cardiac / Pulmonary Rehab', 'Prosthetics & Orthotics',
  ]),
  TradeGroup('Behavioral Health', [
    'Psychiatrist', 'Psychologist', 'Licensed Clinical Social Worker',
    'Licensed Counselor / Therapist', 'Psychiatric Nurse',
    'Substance Use Counselor', 'Crisis Team',
  ]),
  TradeGroup('Home Health & Community Care', [
    'Home Health Nurse', 'Home Health Aide', 'Hospice Nurse',
    'Hospice Aide', 'Palliative Care', 'Personal Care Aide',
    'Visiting Therapist', 'Community Health Worker', 'Chaplain / Spiritual Care',
    'Medical Social Worker', 'Volunteer Coordinator',
  ]),
  TradeGroup('Dental & Vision', [
    'Dentist', 'Dental Hygienist', 'Dental Assistant', 'Oral Surgeon',
    'Optometrist', 'Ophthalmologist', 'Optician',
  ]),
  TradeGroup('Front Office & Patient Access', [
    'Receptionist / Front Desk', 'Scheduler', 'Patient Registration',
    'Referral Coordinator', 'Prior Authorization', 'Patient Advocate',
    'Interpreter / Translator', 'Call Center / Answering Service',
    'Transport Coordinator',
  ]),
  TradeGroup('Billing, Records & IT', [
    'Billing / Coding', 'Insurance Verification', 'Collections',
    'Medical Records / HIM', 'Medical Transcription', 'IT / EHR Support',
    'Telehealth Support', 'Biomedical Engineering',
  ]),
  TradeGroup('Facilities & Support', [
    'Environmental Services / Housekeeping', 'Laundry / Linen',
    'Food Service / Dietary', 'Maintenance / Engineering', 'Security',
    'Patient Transport / Orderly', 'Medical Waste', 'Parking / Valet',
    'Supply Delivery',
  ]),
  TradeGroup('Outside Partners', [
    'Insurance Rep', 'Medical Equipment Vendor', 'Pharma / Device Rep',
    'Inspector / Surveyor', 'Staffing Agency', 'Student / Trainee Program',
  ]),
];

List<String> allTrades() => [for (final g in kTradeGroups) ...g.trades];

const kTitleSuggestions = [
  'Owner / Administrator', 'Medical Director', 'Director of Nursing',
  'Clinic Manager', 'Charge Nurse', 'Department Head', 'Team Lead',
  'Physician', 'Nurse Practitioner', 'Registered Nurse', 'Medical Assistant',
  'Therapist', 'Technician', 'Aide', 'Front Desk', 'Student / Trainee',
];
