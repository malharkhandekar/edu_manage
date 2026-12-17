import 'dart:async';

import 'package:flutter/material.dart';
import '../../services/student_roll_service.dart';

class EditStudentScreen extends StatefulWidget {
  final String id;
  final Map student;

  const EditStudentScreen({
    super.key,
    required this.id,
    required this.student,
  });

  @override
  State<EditStudentScreen> createState() => _EditStudentScreenState();
}

class _EditStudentScreenState extends State<EditStudentScreen> {
  late TextEditingController nameController;
  late TextEditingController rollController;
  late TextEditingController parentController;
  late TextEditingController phoneController;
  late String selectedClass;
  bool _isLoading = false;

  final List<String> classes = [
    "Class 1",
    "Class 2",
    "Class 3",
    "Class 4",
    "Class 5",
    "Class 6",
    "Class 7",
    "Class 8",
    "Class 9",
    "Class 10",
  ];

  @override
  void initState() {
    super.initState();

    // FIX: Use .toString() to handle int/null values from Firestore
    nameController   = TextEditingController(text: widget.student["name"]?.toString() ?? "");
    rollController   = TextEditingController(text: widget.student["roll"]?.toString() ?? "");
    parentController = TextEditingController(text: widget.student["parent"]?.toString() ?? "");
    phoneController  = TextEditingController(text: widget.student["phone"]?.toString() ?? "");

    // FIX: Guard against class value not being in list
    final rawClass = widget.student["class"]?.toString() ?? "";
    selectedClass = classes.contains(rawClass) ? rawClass : classes.first;
  }

  @override
  void dispose() {
    nameController.dispose();
    rollController.dispose();
    parentController.dispose();
    phoneController.dispose();
    super.dispose();
  }

  Future<void> updateStudent() async {
    if (_isLoading) return;

    final roll = StudentRollService.parseRoll(rollController.text);
    final originalRoll = widget.student["roll"]?.toString() ?? "";
    final keepTemporary = originalRoll.startsWith("TEMP-") &&
        rollController.text.trim() == originalRoll;
    if (nameController.text.trim().isEmpty || (roll == null && !keepTemporary)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Enter a name and a valid positive whole-number roll."),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);
    Timer? pendingTimer;

    try {
      final targetClass = selectedClass;
      final changes = <String, dynamic>{
        "name": nameController.text.trim(),
        "parent": parentController.text.trim(),
        "phone": phoneController.text.trim(),
      };

      // Notify the user about a slow online uniqueness check.
      pendingTimer = Timer(const Duration(seconds: 6), () {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Saving changes on this device..."),
            backgroundColor: Colors.orange,
          ),
        );
      });

      // Validation + update use the same guard as Add Student.
      await StudentRollService.editStudent(
        studentId: widget.id,
        original: Map<String, dynamic>.from(widget.student),
        targetClass: targetClass,
        roll: roll,
        changes: changes,
      );
      if (!mounted) return;

      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Student updated locally. Sync will run automatically."),
          backgroundColor: Colors.green,
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Update failed: $e"),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      pendingTimer?.cancel();
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      style: const TextStyle(fontSize: 15),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: const Color(0xFF2E7D32)),
        filled: true,
        fillColor: const Color(0xFFF1F8F1),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF2E7D32), width: 1.8),
        ),
        labelStyle: const TextStyle(color: Colors.black54),
        floatingLabelStyle: const TextStyle(color: Color(0xFF2E7D32)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7FBF7),
      appBar: AppBar(
        backgroundColor: const Color(0xFF2E7D32),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          "Edit Student",
          style: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.5),
        ),
        centerTitle: true,
      ),

      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            // Header card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.only(bottom: 24),
              decoration: BoxDecoration(
                color: const Color(0xFF2E7D32),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: Colors.white24,
                    child: Text(
                      (widget.student["name"]?.toString() ?? "?").isNotEmpty
                          ? widget.student["name"].toString()[0].toUpperCase()
                          : "?",
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        "Editing record",
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      Text(
                        widget.student["name"]?.toString() ?? "Student",
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const Text(
              "Student Info",
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.black45,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: 10),

            _buildTextField(
              controller: nameController,
              label: "Student Name",
              icon: Icons.person_outline,
            ),
            const SizedBox(height: 14),

            _buildTextField(
              controller: rollController,
              label: "Roll Number",
              icon: Icons.tag,
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 14),

            // Class Dropdown
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF1F8F1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: DropdownButtonFormField<String>(
                value: selectedClass,
                isExpanded: true,
                icon: const Icon(Icons.keyboard_arrow_down, color: Color(0xFF2E7D32)),
                decoration: InputDecoration(
                  labelText: "Class",
                  prefixIcon: const Icon(Icons.class_outlined, color: Color(0xFF2E7D32)),
                  filled: true,
                  fillColor: const Color(0xFFF1F8F1),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFF2E7D32), width: 1.8),
                  ),
                  labelStyle: const TextStyle(color: Colors.black54),
                  floatingLabelStyle: const TextStyle(color: Color(0xFF2E7D32)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                ),
                items: classes.map((item) {
                  return DropdownMenuItem(value: item, child: Text(item));
                }).toList(),
                onChanged: (value) => setState(() => selectedClass = value!),
              ),
            ),

            const SizedBox(height: 24),
            const Text(
              "Parent Info",
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.black45,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: 10),

            _buildTextField(
              controller: parentController,
              label: "Parent Name",
              icon: Icons.supervisor_account_outlined,
            ),
            const SizedBox(height: 14),

            _buildTextField(
              controller: phoneController,
              label: "Phone Number",
              icon: Icons.phone_outlined,
              keyboardType: TextInputType.phone,
            ),

            const SizedBox(height: 32),

            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _isLoading ? null : updateStudent,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2E7D32),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: Colors.grey.shade300,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 2,
                ),
                child: _isLoading
                    ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                )
                    : const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.save_outlined, size: 20),
                    SizedBox(width: 8),
                    Text(
                      "Save Changes",
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}


