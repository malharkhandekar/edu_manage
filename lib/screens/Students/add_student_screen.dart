import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/user_services.dart';

class AddStudentScreen extends StatefulWidget {
  const AddStudentScreen({super.key});

  @override
  State<AddStudentScreen> createState() => _AddStudentScreenState();
}

class _AddStudentScreenState extends State<AddStudentScreen> {
  final _formKey = GlobalKey<FormState>();

  final nameController     = TextEditingController();
  final parentController   = TextEditingController();
  final phoneController    = TextEditingController();
  final discountController = TextEditingController();

  bool loading = false;

  String selectedClass = "Class 1";

  final List<String> classes = [
    "Class 1","Class 2","Class 3","Class 4","Class 5",
    "Class 6","Class 7","Class 8","Class 9","Class 10",
  ];

  final List<String> subjects = [
    "English","Math","Science","Computer","Sanskrit"
  ];

  List<String> selectedSubjects = [];
  Map<String, int> subjectFees  = {};

  final Map<String, TextEditingController> feeControllers = {};

  @override
  void dispose() {
    nameController.dispose();
    parentController.dispose();
    phoneController.dispose();
    discountController.dispose();
    for (final c in feeControllers.values) c.dispose();
    super.dispose();
  }

  TextEditingController _feeController(String subject) {
    return feeControllers.putIfAbsent(
        subject, () => TextEditingController());
  }

  // Highest roll in the class + 1, so a deleted number is never reused
  // while a higher one exists.
  int _nextRoll(QuerySnapshot data) {
    var highest = 0;
    for (final doc in data.docs) {
      final map = doc.data() as Map<String, dynamic>;
      final roll = int.tryParse('${map['roll']}') ?? 0;
      if (roll > highest) highest = roll;
    }
    return highest + 1;
  }

  Future<int> generateRollNo(String studentClass) async {
    final query = UserService.userCollection("students")
        .where("class", isEqualTo: studentClass);
    try {
      final data = await query
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 6));
      return _nextRoll(data);
    } catch (_) {
      try {
        final data = await query.get(const GetOptions(source: Source.cache));
        return _nextRoll(data);
      } catch (_) {
        return DateTime.now().millisecondsSinceEpoch % 100000;
      }
    }
  }

  int get totalFees =>
      subjectFees.values.fold(0, (a, b) => a + b);
  int get discount =>
      int.tryParse(discountController.text) ?? 0;
  int get finalFees =>
      (totalFees - discount).clamp(0, totalFees);

  Future<void> addStudent() async {
    if (loading) return;
    if (!_formKey.currentState!.validate()) return;

    if (selectedSubjects.isEmpty) {
      _snack("Please select at least one subject");
      return;
    }

    for (final s in selectedSubjects) {
      if ((subjectFees[s] ?? 0) <= 0) {
        _snack("Please enter fees for $s");
        return;
      }
    }

    final studentClass = selectedClass;
    final data = <String, dynamic>{
      "name": nameController.text.trim(),
      "class": studentClass,
      "parent": parentController.text.trim(),
      "phone": phoneController.text.trim(),
      "subjects": List<String>.of(selectedSubjects),
      "subjectFees": Map<String, int>.of(subjectFees),
      "discount": discount,
      "fees": finalFees,
      "pendingFees": finalFees,
      "userId": UserService.uid,
      "createdAt": FieldValue.serverTimestamp(),
    };
    setState(() => loading = true);
    Timer? pendingTimer;

    try {
      final rollNo = await generateRollNo(studentClass);
      if (!mounted) return;
      // A new unique ID every time, so no student can replace another.
      final studentRef = UserService.userCollection("students").doc();
      final studentId = studentRef.id;

      final write = studentRef.set({
        ...data,
        "studentId": studentId,
        "roll": rollNo,
      });
      pendingTimer = Timer(const Duration(seconds: 6), () {
        if (mounted) _snack("Sync pending. Waiting for Firebase confirmation.");
      });
      await write;
      pendingTimer.cancel();
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();

      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20)),
          title: const Row(children: [
            Icon(Icons.check_circle, color: Colors.green),
            SizedBox(width: 10),
            Text("Success"),
          ]),
          content: const Text("Student saved and synced successfully ✅"),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text("OK"),
            ),
          ],
        ),
      );

      if (!mounted) return;
      _clearForm();
      Navigator.of(context).pop();

    } catch (e) {
      if (!mounted) return;
      _snack("Error: $e");
    } finally {
      pendingTimer?.cancel();
      if (mounted) setState(() => loading = false);
    }
  }

  void _clearForm() {
    nameController.clear();
    parentController.clear();
    phoneController.clear();
    discountController.clear();
    for (final c in feeControllers.values) c.clear();
    if (mounted) {
      setState(() {
        selectedSubjects.clear();
        subjectFees.clear();
      });
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // ── Theme-aware colors ──────────────────────────────────
    final bgColor       = isDark ? const Color(0xFF0F0F1A) : Colors.grey.shade100;
    final cardColor     = isDark ? const Color(0xFF1C1C2E) : Colors.white;
    final fieldFill     = isDark ? const Color(0xFF252540) : Colors.grey.shade50;
    final borderColor   = isDark ? Colors.white12           : Colors.grey.shade300;
    final labelColor    = isDark ? Colors.white60           : Colors.grey.shade700;
    final iconColor     = isDark ? Colors.white38           : Colors.grey.shade600;
    final dividerColor  = isDark ? Colors.white12           : Colors.grey.shade300;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text("Add Student"),
        elevation: 0,
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [

              // ── Personal Info Card ──────────────────────
              _card(
                title: "Personal Information",
                icon: Icons.person,
                cardColor: cardColor,
                isDark: isDark,
                children: [
                  _field(
                    nameController, "Student Name",
                    icon: Icons.badge,
                    fieldFill: fieldFill,
                    borderColor: borderColor,
                    labelColor: labelColor,
                    iconColor: iconColor,
                    isDark: isDark,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty)
                        return "Name is required";
                      if (!RegExp(r'^[a-zA-Z\s]+$').hasMatch(v.trim()))
                        return "Name must contain letters only";
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  _dropdownField(
                    fieldFill: fieldFill,
                    borderColor: borderColor,
                    labelColor: labelColor,
                    iconColor: iconColor,
                    isDark: isDark,
                  ),
                  const SizedBox(height: 14),
                  _field(
                    parentController, "Parent Name",
                    icon: Icons.family_restroom,
                    fieldFill: fieldFill,
                    borderColor: borderColor,
                    labelColor: labelColor,
                    iconColor: iconColor,
                    isDark: isDark,
                    validator: (v) =>
                    (v == null || v.trim().isEmpty)
                        ? "Parent name is required"
                        : null,
                  ),
                  const SizedBox(height: 14),
                  _field(
                    phoneController, "Phone Number",
                    icon: Icons.phone,
                    fieldFill: fieldFill,
                    borderColor: borderColor,
                    labelColor: labelColor,
                    iconColor: iconColor,
                    isDark: isDark,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(10),
                    ],
                    validator: (v) {
                      if (v == null || v.trim().isEmpty)
                        return "Phone number is required";
                      if (!RegExp(r'^\d{10}$').hasMatch(v.trim()))
                        return "Enter a valid 10-digit number";
                      return null;
                    },
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // ── Subjects Card ───────────────────────────
              _card(
                title: "Subjects & Fees",
                icon: Icons.menu_book,
                cardColor: cardColor,
                isDark: isDark,
                children: [
                  if (selectedSubjects.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.orange.shade900.withOpacity(0.3)
                            : Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isDark
                              ? Colors.orange.shade700
                              : Colors.orange.shade200,
                        ),
                      ),
                      child: Row(children: [
                        Icon(Icons.info_outline,
                            color: Colors.orange.shade400, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          "Select at least one subject",
                          style: TextStyle(
                            color: isDark
                                ? Colors.orange.shade300
                                : Colors.orange.shade700,
                            fontSize: 13,
                          ),
                        ),
                      ]),
                    ),

                  const SizedBox(height: 10),

                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: subjects.map((subject) {
                      final selected = selectedSubjects.contains(subject);
                      return FilterChip(
                        label: Text(
                          subject,
                          style: TextStyle(
                            color: selected
                                ? (isDark
                                ? Colors.blue.shade200
                                : Colors.blue.shade700)
                                : (isDark
                                ? Colors.white70
                                : Colors.grey.shade700),
                          ),
                        ),
                        selected: selected,
                        selectedColor: isDark
                            ? Colors.blue.shade900
                            : Colors.blue.shade100,
                        backgroundColor: isDark
                            ? const Color(0xFF252540)
                            : Colors.grey.shade100,
                        checkmarkColor: isDark
                            ? Colors.blue.shade200
                            : Colors.blue.shade700,
                        side: BorderSide(
                          color: selected
                              ? (isDark
                              ? Colors.blue.shade700
                              : Colors.blue.shade300)
                              : borderColor,
                          width: 0.8,
                        ),
                        onSelected: (value) {
                          setState(() {
                            if (value) {
                              selectedSubjects.add(subject);
                            } else {
                              selectedSubjects.remove(subject);
                              subjectFees.remove(subject);
                              feeControllers[subject]?.clear();
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),

                  if (selectedSubjects.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Divider(color: dividerColor),
                    const SizedBox(height: 8),
                    ...selectedSubjects.map((subject) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: TextFormField(
                          controller: _feeController(subject),
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: TextStyle(
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                          decoration: InputDecoration(
                            labelText: "$subject Fees",
                            labelStyle: TextStyle(color: labelColor),
                            prefixText: "₹ ",
                            prefixStyle: TextStyle(
                              color: isDark ? Colors.white70 : Colors.black87,
                            ),
                            prefixIcon: Icon(
                              Icons.currency_rupee,
                              size: 18,
                              color: iconColor,
                            ),
                            filled: true,
                            fillColor: fieldFill,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: borderColor),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: borderColor),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                  color: Colors.blue, width: 1.5),
                            ),
                          ),
                          onChanged: (v) {
                            setState(() {
                              subjectFees[subject] = int.tryParse(v) ?? 0;
                            });
                          },
                          validator: (v) {
                            if (selectedSubjects.contains(subject)) {
                              if (v == null || v.isEmpty)
                                return "Enter fees for $subject";
                              if ((int.tryParse(v) ?? 0) <= 0)
                                return "Fees must be greater than 0";
                            }
                            return null;
                          },
                        ),
                      );
                    }),
                  ],
                ],
              ),

              const SizedBox(height: 12),

              // ── Fees Summary Card ───────────────────────
              if (selectedSubjects.isNotEmpty)
                _card(
                  title: "Fees Summary",
                  icon: Icons.receipt_long,
                  cardColor: cardColor,
                  isDark: isDark,
                  children: [
                    TextFormField(
                      controller: discountController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      style: TextStyle(
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                      decoration: InputDecoration(
                        labelText: "Discount",
                        labelStyle: TextStyle(color: labelColor),
                        prefixText: "₹ ",
                        prefixStyle: TextStyle(
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                        prefixIcon: Icon(
                          Icons.discount,
                          size: 18,
                          color: iconColor,
                        ),
                        filled: true,
                        fillColor: fieldFill,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: borderColor),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: borderColor),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                              color: Colors.blue, width: 1.5),
                        ),
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (v) {
                        final d = int.tryParse(v ?? "") ?? 0;
                        if (d > totalFees)
                          return "Discount cannot exceed total fees ₹$totalFees";
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    _feeRow("Total Fees", "₹$totalFees",
                        isDark ? Colors.white60 : Colors.grey.shade700,
                        labelColor: labelColor),
                    const SizedBox(height: 6),
                    _feeRow("Discount", "- ₹$discount",
                        isDark ? Colors.orange.shade300 : Colors.orange,
                        labelColor: labelColor),
                    Divider(height: 20, color: dividerColor),
                    _feeRow("Final Fees", "₹$finalFees",
                        isDark ? Colors.green.shade300 : Colors.green,
                        bold: true,
                        labelColor: labelColor),
                  ],
                ),

              const SizedBox(height: 20),

              // ── Save Button ─────────────────────────────
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton.icon(
                  onPressed: loading ? null : addStudent,
                  icon: loading
                      ? const SizedBox(
                      width: 20, height: 20,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                      : const Icon(Icons.save),
                  label: Text(
                      loading ? "Saving..." : "Save Student",
                      style: const TextStyle(fontSize: 16)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),

              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  // ── Card wrapper ──────────────────────────────────────────
  Widget _card({
    required String title,
    required IconData icon,
    required Color cardColor,
    required bool isDark,
    required List<Widget> children,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withOpacity(0.4)
                : Colors.black.withOpacity(0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon,
                  color: isDark ? Colors.blue.shade300 : Colors.blue,
                  size: 20),
              const SizedBox(width: 8),
              Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
            ]),
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      ),
    );
  }

  // ── Text field ────────────────────────────────────────────
  Widget _field(
      TextEditingController controller,
      String label, {
        IconData? icon,
        required Color fieldFill,
        required Color borderColor,
        required Color labelColor,
        required Color iconColor,
        required bool isDark,
        TextInputType keyboardType = TextInputType.text,
        List<TextInputFormatter>? inputFormatters,
        String? Function(String?)? validator,
      }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      validator: validator,
      style: TextStyle(
        color: isDark ? Colors.white : Colors.black87,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: labelColor),
        prefixIcon: icon != null
            ? Icon(icon, size: 20, color: iconColor)
            : null,
        filled: true,
        fillColor: fieldFill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.blue, width: 1.5),
        ),
      ),
    );
  }

  // ── Class dropdown ────────────────────────────────────────
  Widget _dropdownField({
    required Color fieldFill,
    required Color borderColor,
    required Color labelColor,
    required Color iconColor,
    required bool isDark,
  }) {
    return DropdownButtonFormField<String>(
      value: selectedClass,
      dropdownColor: isDark ? const Color(0xFF1C1C2E) : Colors.white,
      style: TextStyle(
        color: isDark ? Colors.white : Colors.black87,
        fontSize: 14,
      ),
      decoration: InputDecoration(
        labelText: "Class",
        labelStyle: TextStyle(color: labelColor),
        prefixIcon: Icon(Icons.class_, size: 20, color: iconColor),
        filled: true,
        fillColor: fieldFill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.blue, width: 1.5),
        ),
      ),
      items: classes
          .map((e) => DropdownMenuItem(value: e, child: Text(e)))
          .toList(),
      onChanged: (v) => setState(() => selectedClass = v!),
    );
  }

  // ── Fee summary row ───────────────────────────────────────
  Widget _feeRow(
      String label,
      String value,
      Color valueColor, {
        bool bold = false,
        required Color labelColor,
      }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: labelColor,
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontWeight: FontWeight.bold,
            fontSize: bold ? 17 : 14,
          ),
        ),
      ],
    );
  }
}
