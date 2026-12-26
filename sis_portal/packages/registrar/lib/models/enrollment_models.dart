class EnrollmentFormModel {
  final String firstName;
  final String middleName;
  final String lastName;
  final String suffix;
  final String dateOfBirth;
  final String placeOfBirth;
  final String sex;
  final String civilStatus;
  final String nationality;
  final String mobileNumber;
  final String? houseStreet;
  final String barangay;
  final String cityMunicipality;
  final String province;
  final String zipCode;
  final String lastSchoolAttended;
  final String schoolAddress;
  final String? programTrackStrand;
  final String yearGraduated;
  final String previousCollege;
  final String previousCourse;
  final int yearLevel;
  final String? previousStudentID;

  // Personal / Demographic
  final String? gender;
  final int? age;
  final String? bloodType;
  final String? religion;
  final String? facebookName;

  // Secondary / Provincial Address
  final String? provHouseStreet;
  final String? provBarangay;
  final String? provCityMunicipality;
  final String? provProvince;
  final String? provZipCode;

  // Enrollment Metadata
  final int? studentType;
  final String? lrn;
  final String? academicYear;
  final String? incomingCourse;

  // Family Background
  final String? birthOrder;
  final int? numberOfSiblings;
  final String? familyStatus;

  // Medical / Multi-Select
  final List<String>? presentMedicalConditions;
  final List<String>? pastMedicalHistory;
  final List<String>? immunizationHistory;

  // Family Health History (free text)
  final String? familyMedicalConditionsNotes;
  final String? ongoingMedications;
  final String? developmentalConditions;
  final String? otherMedicalDiagnosis;

  const EnrollmentFormModel({
    required this.firstName,
    required this.middleName,
    required this.lastName,
    required this.suffix,
    required this.dateOfBirth,
    required this.placeOfBirth,
    required this.sex,
    required this.civilStatus,
    required this.nationality,
    required this.mobileNumber,
    this.houseStreet,
    required this.barangay,
    required this.cityMunicipality,
    required this.province,
    required this.zipCode,
    required this.lastSchoolAttended,
    required this.schoolAddress,
    this.programTrackStrand,
    required this.yearGraduated,
    required this.previousCollege,
    required this.previousCourse,
    required this.yearLevel,
    this.previousStudentID,
    this.gender,
    this.age,
    this.bloodType,
    this.religion,
    this.facebookName,
    this.provHouseStreet,
    this.provBarangay,
    this.provCityMunicipality,
    this.provProvince,
    this.provZipCode,
    this.studentType,
    this.lrn,
    this.academicYear,
    this.incomingCourse,
    this.birthOrder,
    this.numberOfSiblings,
    this.familyStatus,
    this.presentMedicalConditions,
    this.pastMedicalHistory,
    this.immunizationHistory,
    this.familyMedicalConditionsNotes,
    this.ongoingMedications,
    this.developmentalConditions,
    this.otherMedicalDiagnosis,
  });

  factory EnrollmentFormModel.fromJson(Map<String, dynamic> json) {
    return EnrollmentFormModel(
      firstName: json['firstName'] as String? ?? '',
      middleName: json['middleName'] as String? ?? '',
      lastName: json['lastName'] as String? ?? '',
      suffix: json['suffix'] as String? ?? '',
      dateOfBirth: json['dateOfBirth'] as String? ?? '',
      placeOfBirth: json['placeOfBirth'] as String? ?? '',
      sex: json['sex'] as String? ?? '',
      civilStatus: json['civilStatus'] as String? ?? '',
      nationality: json['nationality'] as String? ?? '',
      mobileNumber: json['mobileNumber'] as String? ?? '',
      houseStreet: json['houseStreet'] as String?,
      barangay: json['barangay'] as String? ?? '',
      cityMunicipality: json['cityMunicipality'] as String? ??
          json['cityOfMunicipality'] as String? ??
          '',
      province: json['province'] as String? ?? '',
      zipCode: json['zipCode'] as String? ?? '',
      lastSchoolAttended: json['lastSchoolAttended'] as String? ?? '',
      schoolAddress: json['schoolAddress'] as String? ?? '',
      programTrackStrand: json['programTrackStrand'] as String? ??
          json['shsStrand']?.toString(),
      yearGraduated: json['yearGraduated'] as String? ?? '',
      previousCollege: json['previousCollege'] as String? ?? '',
      previousCourse: json['previousCourse'] as String? ?? '',
      yearLevel: (json['yearLevel'] is num && (json['yearLevel'] as num) > 0)
          ? (json['yearLevel'] as num).toInt()
          : 1,
      previousStudentID: json['previousStudentID'] as String?,
      gender: json['gender'] as String?,
      age: json['age'] is num
          ? (json['age'] as num).toInt()
          : int.tryParse(json['age']?.toString() ?? ''),
      bloodType: json['bloodType'] as String?,
      religion: json['religion'] as String?,
      facebookName: json['facebookName'] as String?,
      provHouseStreet: json['provHouseStreet'] as String?,
      provBarangay: json['provBarangay'] as String?,
      provCityMunicipality: json['provCityMunicipality'] as String?,
      provProvince: json['provProvince'] as String?,
      provZipCode: json['provZipCode'] as String?,
      studentType: json['studentType'] is num
          ? (json['studentType'] as num).toInt()
          : int.tryParse(json['studentType']?.toString() ?? ''),
      lrn: json['lrn'] as String?,
      academicYear: json['academicYear'] as String?,
      incomingCourse: json['incomingCourse'] as String?,
      birthOrder: json['birthOrder'] as String?,
      numberOfSiblings: json['numberOfSiblings'] is num
          ? (json['numberOfSiblings'] as num).toInt()
          : int.tryParse(json['numberOfSiblings']?.toString() ?? ''),
      familyStatus: json['familyStatus'] as String?,
      presentMedicalConditions: (json['presentMedicalConditions'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          (json['familyMedicalConditionsSelected'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList(),
      pastMedicalHistory: (json['pastMedicalHistory'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
      immunizationHistory: (json['immunizationHistory'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
      familyMedicalConditionsNotes:
          json['familyMedicalConditionsNotes'] as String?,
      ongoingMedications: json['ongoingMedications'] as String?,
      developmentalConditions: json['developmentalConditions'] as String?,
      otherMedicalDiagnosis: json['otherMedicalDiagnosis'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'firstName': firstName,
        'middleName': middleName,
        'lastName': lastName,
        'suffix': suffix,
        'dateOfBirth': dateOfBirth,
        'placeOfBirth': placeOfBirth,
        'sex': sex,
        'civilStatus': civilStatus,
        'nationality': nationality,
        'mobileNumber': mobileNumber,
        if (houseStreet != null) 'houseStreet': houseStreet,
        'barangay': barangay,
        'cityMunicipality': cityMunicipality,
        'province': province,
        'zipCode': zipCode,
        'lastSchoolAttended': lastSchoolAttended,
        'schoolAddress': schoolAddress,
        if (programTrackStrand != null) 'programTrackStrand': programTrackStrand,
        'yearGraduated': yearGraduated,
        'previousCollege': previousCollege,
        'previousCourse': previousCourse,
        'yearLevel': yearLevel,
        if (previousStudentID != null) 'previousStudentID': previousStudentID,
        if (gender != null) 'gender': gender,
        if (age != null) 'age': age,
        if (bloodType != null) 'bloodType': bloodType,
        if (religion != null) 'religion': religion,
        if (facebookName != null) 'facebookName': facebookName,
        if (provHouseStreet != null) 'provHouseStreet': provHouseStreet,
        if (provBarangay != null) 'provBarangay': provBarangay,
        if (provCityMunicipality != null)
          'provCityMunicipality': provCityMunicipality,
        if (provProvince != null) 'provProvince': provProvince,
        if (provZipCode != null) 'provZipCode': provZipCode,
        if (studentType != null) 'studentType': studentType,
        if (lrn != null) 'lrn': lrn,
        if (academicYear != null) 'academicYear': academicYear,
        if (incomingCourse != null) 'incomingCourse': incomingCourse,
        if (birthOrder != null) 'birthOrder': birthOrder,
        if (numberOfSiblings != null) 'numberOfSiblings': numberOfSiblings,
        if (familyStatus != null) 'familyStatus': familyStatus,
        // The application form on the server calls these "family medical conditions".
        if (presentMedicalConditions != null)
          'familyMedicalConditionsSelected': presentMedicalConditions,
        if (pastMedicalHistory != null)
          'pastMedicalHistory': pastMedicalHistory,
        if (immunizationHistory != null)
          'immunizationHistory': immunizationHistory,
        if (familyMedicalConditionsNotes != null)
          'familyMedicalConditionsNotes': familyMedicalConditionsNotes,
        if (ongoingMedications != null)
          'ongoingMedications': ongoingMedications,
        if (developmentalConditions != null)
          'developmentalConditions': developmentalConditions,
        if (otherMedicalDiagnosis != null)
          'otherMedicalDiagnosis': otherMedicalDiagnosis,
      };

  String get fullName =>
      '${firstName.isNotEmpty ? firstName : ''} ${middleName.isNotEmpty ? middleName : ''} $lastName'
          .replaceAll(RegExp(r'  +'), ' ')
          .trim();

  String get strandName =>
      (programTrackStrand != null && programTrackStrand!.isNotEmpty)
          ? programTrackStrand!
          : '—';
}

class ContactModel {
  final String firstName;
  final String? middleName;
  final String lastName;
  final int relationType;
  final String occupation;
  final String contactNo;
  final String? email;
  final String? dateOfBirth;
  final String? workplace;
  final String? facebookAccount;
  final bool? livingWithGuardian;
  final String? guardianRelationshipDescription;

  const ContactModel({
    required this.firstName,
    this.middleName,
    required this.lastName,
    required this.relationType,
    required this.occupation,
    required this.contactNo,
    this.email,
    this.dateOfBirth,
    this.workplace,
    this.facebookAccount,
    this.livingWithGuardian,
    this.guardianRelationshipDescription,
  });

  factory ContactModel.fromJson(Map<String, dynamic> json) {
    return ContactModel(
      firstName: json['firstName'] as String? ?? '',
      middleName: json['middleName'] as String?,
      lastName: json['lastName'] as String? ?? '',
      relationType: json['relationType'] is int
          ? json['relationType'] as int
          : (int.tryParse(json['relationType']?.toString() ?? '') ?? 1),
      occupation: json['occupation'] as String? ?? '',
      contactNo: json['contactNo'] as String? ?? '',
      email: json['email'] as String?,
      dateOfBirth: json['dateOfBirth'] as String?,
      workplace: json['workplace'] as String?,
      facebookAccount: json['facebookAccount'] as String?,
      livingWithGuardian: json['livingWithGuardian'] as bool?,
      guardianRelationshipDescription:
          json['guardianRelationshipDescription'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'firstName': firstName,
        if (middleName != null && middleName!.trim().isNotEmpty) 'middleName': middleName!.trim(),
        'lastName': lastName,
        'relationType': relationType,
        'occupation': occupation,
        'contactNo': contactNo,
        if (email != null) 'email': email,
        if (dateOfBirth != null) 'dateOfBirth': dateOfBirth,
        if (workplace != null) 'workplace': workplace,
        if (facebookAccount != null) 'facebookAccount': facebookAccount,
        if (livingWithGuardian != null)
          'livingWithGuardian': livingWithGuardian,
        if (guardianRelationshipDescription != null)
          'guardianRelationshipDescription': guardianRelationshipDescription,
      };

  /// First, middle and last name, skipping any that are blank.
  String get fullName => [firstName, middleName ?? '', lastName].map((s) => s.trim()).where((s) => s.isNotEmpty).join(' ');

  String get relationName {
    switch (relationType) {
      case 1:
        return 'Father';
      case 2:
        return 'Mother';
      case 3:
        return 'Guardian';
      case 4:
        return 'Sibling';
      case 5:
        return 'Spouse';
      case 6:
        return 'Other';
      default:
        return relationType > 0 ? 'Relation #$relationType' : '—';
    }
  }
}



class EnrollmentResponseDataModel {
  final EnrollmentFormModel? form;
  final List<ContactModel> contacts;
  final String? intendedProgramCode;

  const EnrollmentResponseDataModel({
    this.form,
    this.contacts = const [],
    this.intendedProgramCode,
  });

  factory EnrollmentResponseDataModel.fromJson(Map<String, dynamic> json) {
    EnrollmentFormModel? form;
    String? intendedProgramCode;
    if (json['form'] != null && json['form'] is Map<String, dynamic>) {
      final formJson = json['form'] as Map<String, dynamic>;
      form = EnrollmentFormModel.fromJson(formJson);
      intendedProgramCode = formJson['intendedProgramCode'] as String?;
    }
    List<ContactModel> contacts = [];
    if (json['contacts'] != null && json['contacts'] is List) {
      contacts = (json['contacts'] as List<dynamic>)
          .map((e) => ContactModel.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    return EnrollmentResponseDataModel(
      form: form,
      contacts: contacts,
      intendedProgramCode: intendedProgramCode ?? json['intendedProgramCode'] as String?,
    );
  }
}

/// The reference an applicant is shown and emailed after the public form: the first block of the
/// response id, upper-cased (the API's PublicEnrollmentService.ReferenceFor).
String applicationReference(String responseId) => responseId.split('-').first.toUpperCase();

class EnrollmentResponseModel {
  final String responseId;
  final DateTime timestamp;
  final String emailAddress;
  final bool isProcessed;
  final EnrollmentResponseDataModel? data;

  String get reference => applicationReference(responseId);

  const EnrollmentResponseModel({
    required this.responseId,
    required this.timestamp,
    required this.emailAddress,
    required this.isProcessed,
    this.data,
  });

  factory EnrollmentResponseModel.fromJson(Map<String, dynamic> json) {
    return EnrollmentResponseModel(
      responseId: json['responseID'] as String? ?? json['responseId'] as String? ?? '',
      timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ??
          DateTime.now(),
      emailAddress: json['emailAddress'] as String? ?? '',
      isProcessed: json['isProcessed'] as bool? ?? false,
      data: json['data'] != null && json['data'] is Map<String, dynamic>
          ? EnrollmentResponseDataModel.fromJson(json['data'] as Map<String, dynamic>)
          : null,
    );
  }
}

/// What the Registrar narrowed the Enrollment list to. Immutable, so a reload cannot quietly
/// lose half of it: the list reloads after every action, and the filters have to survive that.
class EnrollmentListFilters {
  final String? schoolYear;
  final int? semester;
  final int? yearLevel;

  /// True = old students only, false = new students only, null = both.
  final bool? isReturning;
  final int? programId;

  /// The Paid column: true = Accounting ticked this term's enrollment fee, false = it has not.
  final bool? enrollmentFeePaid;
  final DateTime? confirmedFrom;
  final DateTime? confirmedTo;
  final String? search;

  const EnrollmentListFilters({
    this.schoolYear,
    this.semester,
    this.yearLevel,
    this.isReturning,
    this.programId,
    this.enrollmentFeePaid,
    this.confirmedFrom,
    this.confirmedTo,
    this.search,
  });

  bool get isEmpty =>
      schoolYear == null &&
      semester == null &&
      yearLevel == null &&
      isReturning == null &&
      programId == null &&
      enrollmentFeePaid == null &&
      confirmedFrom == null &&
      confirmedTo == null &&
      (search == null || search!.trim().isEmpty);

  /// How many filters are on, for the little count beside "Filters".
  int get count => [
        schoolYear,
        semester,
        yearLevel,
        isReturning,
        programId,
        enrollmentFeePaid,
        confirmedFrom,
        confirmedTo,
        (search != null && search!.trim().isNotEmpty) ? search : null,
      ].where((v) => v != null).length;

  /// Passing null for a field keeps it; clearing one needs its own clear flag, because null
  /// has to stay usable as a real value ("no school year chosen").
  EnrollmentListFilters copyWith({
    String? schoolYear,
    int? semester,
    int? yearLevel,
    bool? isReturning,
    int? programId,
    bool? enrollmentFeePaid,
    DateTime? confirmedFrom,
    DateTime? confirmedTo,
    String? search,
    bool clearSchoolYear = false,
    bool clearSemester = false,
    bool clearYearLevel = false,
    bool clearIsReturning = false,
    bool clearProgram = false,
    bool clearPaid = false,
    bool clearConfirmedFrom = false,
    bool clearConfirmedTo = false,
    bool clearSearch = false,
  }) =>
      EnrollmentListFilters(
        schoolYear: clearSchoolYear ? null : (schoolYear ?? this.schoolYear),
        semester: clearSemester ? null : (semester ?? this.semester),
        yearLevel: clearYearLevel ? null : (yearLevel ?? this.yearLevel),
        isReturning: clearIsReturning ? null : (isReturning ?? this.isReturning),
        programId: clearProgram ? null : (programId ?? this.programId),
        enrollmentFeePaid: clearPaid ? null : (enrollmentFeePaid ?? this.enrollmentFeePaid),
        confirmedFrom: clearConfirmedFrom ? null : (confirmedFrom ?? this.confirmedFrom),
        confirmedTo: clearConfirmedTo ? null : (confirmedTo ?? this.confirmedTo),
        search: clearSearch ? null : (search ?? this.search),
      );
}

class EnrollmentApplicationModel {
  final String applicationId;
  final String responseId;
  final int programId;
  final String termId;
  final int status;
  final String? reviewedByUserId;
  final String? studentUserId;
  final DateTime createdAt;
  final String? createdByUserId;
  final String? schoolEmail;
  final EnrollmentFormModel? form;
  final List<ContactModel> contacts;

  /// An old student who enrolled again from the Student Portal.
  final bool isReturning;

  /// What a returning student changed since their last enrollment ("Mobile Number", "Father"...).
  final List<String> changedFields;

  /// Accounting is holding this student for an unpaid balance. Their hold, not an amount:
  /// no money is stored anywhere in this system.
  final bool hasUnpaidBalance;

  /// Accounting has ticked "Enrollment fee paid" for this student in this term. Confirm needs it.
  final bool enrollmentFeePaid;

  /// Why the enrollment went ahead without the fee, if it did.
  final String? unpaidFeeReason;

  /// Approving or confirming needs a reason first: no fee, and none given yet.
  bool get needsFeeReason => !enrollmentFeePaid && unpaidFeeReason == null;

  /// When the Registrar confirmed this term's enrollment. Not the day the form arrived.
  final DateTime? confirmedAt;

  final DateTime? withdrawnAt;
  final String? withdrawnReason;

  /// When and why the Registrar rejected the application (UAT-005).
  final DateTime? rejectedAt;
  final String? rejectionReason;

  const EnrollmentApplicationModel({
    required this.applicationId,
    required this.responseId,
    required this.programId,
    required this.termId,
    required this.status,
    this.reviewedByUserId,
    this.studentUserId,
    required this.createdAt,
    this.createdByUserId,
    this.schoolEmail,
    this.form,
    this.contacts = const [],
    this.isReturning = false,
    this.changedFields = const [],
    this.hasUnpaidBalance = false,
    this.enrollmentFeePaid = false,
    this.unpaidFeeReason,
    this.confirmedAt,
    this.withdrawnAt,
    this.withdrawnReason,
    this.rejectedAt,
    this.rejectionReason,
  });

  factory EnrollmentApplicationModel.fromJson(Map<String, dynamic> json) {
    return EnrollmentApplicationModel(
      applicationId: json['applicationID'] as String? ?? json['applicationId'] as String? ?? '',
      responseId: json['responseID'] as String? ?? json['responseId'] as String? ?? '',
      programId: (json['programID'] as num?)?.toInt() ?? (json['programId'] as num?)?.toInt() ?? 0,
      termId: json['termID'] as String? ?? json['termId'] as String? ?? '',
      status: (json['status'] as num?)?.toInt() ?? 1,
      reviewedByUserId: json['reviewedByUserID'] as String? ?? json['reviewedByUserId'] as String?,
      studentUserId: json['studentUserID'] as String? ?? json['studentUserId'] as String?,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
      createdByUserId: json['createdByUserID'] as String? ?? json['createdByUserId'] as String?,
      schoolEmail: json['schoolEmail'] as String?,
      isReturning: json['isReturning'] as bool? ?? false,
      hasUnpaidBalance: json['hasUnpaidBalance'] as bool? ?? false,
      enrollmentFeePaid: json['enrollmentFeePaid'] as bool? ?? false,
      unpaidFeeReason: json['unpaidFeeReason'] as String?,
      confirmedAt: DateTime.tryParse(json['confirmedAt'] as String? ?? '')?.toLocal(),
      withdrawnAt: DateTime.tryParse(json['withdrawnAt'] as String? ?? '')?.toLocal(),
      withdrawnReason: json['withdrawnReason'] as String?,
      rejectedAt: DateTime.tryParse(json['rejectedAt'] as String? ?? '')?.toLocal(),
      rejectionReason: json['rejectionReason'] as String?,
      changedFields: [for (final f in json['changedFields'] as List<dynamic>? ?? const []) f as String],
      form: json['form'] != null
          ? EnrollmentFormModel.fromJson(
              json['form'] as Map<String, dynamic>)
          : null,
      contacts: (json['contacts'] as List<dynamic>?)
              ?.map((e) =>
                  ContactModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }

  String get statusLabel {
    switch (status) {
      case 1:
        return 'Pending';
      case 2:
        return 'Approved';
      case 3:
        return 'Rejected';
      case 4:
        return 'Active';
      case 5:
        return 'Confirmed';
      case 6:
        return 'Withdrawn';
      default:
        return 'Unknown';
    }
  }

  /// The student exists and this term is not confirmed or withdrawn yet, so confirming is the
  /// Registrar's next step.
  bool get canConfirm => status == 4;

  /// Anything that became an enrollment can be withdrawn; a rejected application never was one.
  bool get canWithdraw => status != 3 && status != 6;
}
