import 'dart:io';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

import '../../src/models.dart';
import '../login_screen.dart';

// Import firebase_auth with a prefix to avoid naming conflict with models.dart User
import 'package:firebase_auth/firebase_auth.dart' as firebase_auth;

class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({super.key, required this.currentUser});

  final firebase_auth.User currentUser;

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen> {
  final _electionFormKey = GlobalKey<FormState>();
  final _candidateFormKey = GlobalKey<FormState>();
  final _newElectionTitleController = TextEditingController();
  final _newElectionDescriptionController = TextEditingController();
  final _newElectionStartsController = TextEditingController();
  final _newElectionEndsController = TextEditingController();
  final _newElectionPositionsController = TextEditingController();

  final _candidateNameController = TextEditingController();
  final _candidatePositionController = TextEditingController();
  final _candidateBioController = TextEditingController();

  File? _selectedPhotoFile;
  String? _uploadedPhotoUrl;
  Election? _selectedElection;
  bool _isUploading = false;
  bool _isLoading = false;
  double _uploadProgress = 0.0;

  // Firebase instances
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final firebase_auth.FirebaseAuth _auth = firebase_auth.FirebaseAuth.instance;

  // Image picker instance
  final ImagePicker _imagePicker = ImagePicker();

  @override
  void dispose() {
    _newElectionTitleController.dispose();
    _newElectionDescriptionController.dispose();
    _newElectionStartsController.dispose();
    _newElectionEndsController.dispose();
    _newElectionPositionsController.dispose();
    _candidateNameController.dispose();
    _candidatePositionController.dispose();
    _candidateBioController.dispose();
    super.dispose();
  }

  Future<void> _pickPhotoFromCamera() async {
    try {
      final XFile? photo = await _imagePicker.pickImage(
        source: ImageSource.camera,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 85,
      );

      if (photo != null && mounted) {
        setState(() {
          _selectedPhotoFile = File(photo.path);
          _uploadedPhotoUrl = null;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error picking photo from camera: ${e.toString()}'),
          ),
        );
      }
    }
  }

  Future<void> _pickPhotoFromGallery() async {
    try {
      final XFile? photo = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 85,
      );

      if (photo != null && mounted) {
        setState(() {
          _selectedPhotoFile = File(photo.path);
          _uploadedPhotoUrl = null;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error picking photo from gallery: ${e.toString()}'),
          ),
        );
      }
    }
  }

  void _showPhotoPickerDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Select Photo Source'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: const Text('Take a Photo'),
              onTap: () {
                Navigator.pop(context);
                _pickPhotoFromCamera();
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Choose from Gallery'),
              onTap: () {
                Navigator.pop(context);
                _pickPhotoFromGallery();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> _uploadPhotoToFirebase(String candidateName) async {
    if (_selectedPhotoFile == null) return null;

    try {
      if (mounted) {
        setState(() {
          _isUploading = true;
          _uploadProgress = 0.0;
        });
      }

      // Create a unique file name
      final String fileName =
          '${DateTime.now().millisecondsSinceEpoch}_${candidateName.replaceAll(' ', '_')}.jpg';
      final Reference storageRef = _storage.ref().child(
        'candidate_photos/$fileName',
      );

      // Upload file with progress tracking
      final UploadTask uploadTask = storageRef.putFile(_selectedPhotoFile!);

      // Listen to upload progress
      uploadTask.snapshotEvents.listen((TaskSnapshot snapshot) {
        if (mounted) {
          setState(() {
            _uploadProgress = snapshot.bytesTransferred / snapshot.totalBytes;
          });
        }
      });

      // Wait for upload to complete
      final TaskSnapshot snapshot = await uploadTask;

      // Get download URL
      final String downloadUrl = await snapshot.ref.getDownloadURL();

      return downloadUrl;
    } catch (e) {
      debugPrint('Error uploading photo: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to upload photo: ${e.toString()}')),
        );
      }
      return null;
    } finally {
      if (mounted) {
        setState(() {
          _isUploading = false;
          _uploadProgress = 0.0;
        });
      }
    }
  }

  Future<void> _createElection() async {
    if (!_electionFormKey.currentState!.validate()) return;

    final title = _newElectionTitleController.text.trim();
    final description = _newElectionDescriptionController.text.trim();
    final startsAt = DateTime.tryParse(
      _newElectionStartsController.text.trim(),
    );
    final endsAt = DateTime.tryParse(_newElectionEndsController.text.trim());
    final positions = _newElectionPositionsController.text
        .split(',')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();

    if (startsAt == null || endsAt == null || endsAt.isBefore(startsAt)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Please provide valid start and end dates. Use YYYY-MM-DD format.',
            ),
          ),
        );
      }
      return;
    }

    if (mounted) {
      setState(() {
        _isLoading = true;
      });
    }

    try {
      // Create election document in Firestore
      final electionData = {
        'title': title,
        'description': description,
        'startsAt': Timestamp.fromDate(startsAt),
        'endsAt': Timestamp.fromDate(endsAt),
        'positions': positions,
        'createdAt': FieldValue.serverTimestamp(),
        'createdBy': _auth.currentUser?.uid,
        'isActive': true,
        'totalVotes': 0,
      };

      final docRef = await _firestore.collection('elections').add(electionData);

      // Create subcollection for votes
      await docRef.collection('votes').doc('stats').set({
        'totalVotes': 0,
        'lastUpdated': FieldValue.serverTimestamp(),
      });

      // Clear form
      _newElectionTitleController.clear();
      _newElectionDescriptionController.clear();
      _newElectionStartsController.clear();
      _newElectionEndsController.clear();
      _newElectionPositionsController.clear();

      if (mounted) {
        setState(() {
          _selectedElection = null;
          _isLoading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('New election created successfully!')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to create election: ${e.toString()}')),
        );
      }
    }
  }

  Future<void> _addCandidate() async {
    if (!_candidateFormKey.currentState!.validate()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please fill all candidate fields')),
        );
      }
      return;
    }

    if (_selectedElection == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please select an election')),
        );
      }
      return;
    }

    if (mounted) {
      setState(() {
        _isUploading = true;
      });
    }

    try {
      // Upload photo to Firebase Storage
      String? photoUrl;
      if (_selectedPhotoFile != null) {
        photoUrl = await _uploadPhotoToFirebase(
          _candidateNameController.text.trim(),
        );
      }

      // Use default placeholder if no photo uploaded
      photoUrl ??=
          'https://picsum.photos/seed/${DateTime.now().millisecondsSinceEpoch}/200/200';

      // Add candidate to Firestore
      final candidateData = {
        'name': _candidateNameController.text.trim(),
        'position': _candidatePositionController.text.trim(),
        'photoUrl': photoUrl,
        'bio': _candidateBioController.text.trim(),
        'electionId': _selectedElection!.id,
        'votes': 0,
        'createdAt': FieldValue.serverTimestamp(),
        'createdBy': _auth.currentUser?.uid,
      };

      await _firestore
          .collection('elections')
          .doc(_selectedElection!.id)
          .collection('candidates')
          .add(candidateData);

      // Clear form
      _candidateNameController.clear();
      _candidatePositionController.clear();
      _selectedPhotoFile = null;
      _uploadedPhotoUrl = null;
      _candidateBioController.clear();

      if (mounted) {
        setState(() {
          _isUploading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Candidate added to election successfully!'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isUploading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to add candidate: ${e.toString()}')),
        );
      }
    }
  }

  Future<void> _logout() async {
    await _auth.signOut();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Panel'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: _logout,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Admin: ${widget.currentUser.displayName ?? widget.currentUser.email ?? 'Admin'}',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),

                // Create Election Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Create Election',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Form(
                          key: _electionFormKey,
                          child: Column(
                            children: [
                              TextFormField(
                                controller: _newElectionTitleController,
                                decoration: const InputDecoration(
                                  labelText: 'Election Title',
                                ),
                                validator: (value) =>
                                    (value == null || value.trim().isEmpty)
                                    ? 'Enter a title'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _newElectionDescriptionController,
                                decoration: const InputDecoration(
                                  labelText: 'Description',
                                ),
                                validator: (value) =>
                                    (value == null || value.trim().isEmpty)
                                    ? 'Enter a description'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _newElectionStartsController,
                                decoration: const InputDecoration(
                                  labelText: 'Starts At (YYYY-MM-DD)',
                                ),
                                validator: (value) =>
                                    (value == null || value.trim().isEmpty)
                                    ? 'Enter a start date'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _newElectionEndsController,
                                decoration: const InputDecoration(
                                  labelText: 'Ends At (YYYY-MM-DD)',
                                ),
                                validator: (value) =>
                                    (value == null || value.trim().isEmpty)
                                    ? 'Enter an end date'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _newElectionPositionsController,
                                decoration: const InputDecoration(
                                  labelText: 'Positions (comma separated)',
                                ),
                                validator: (value) =>
                                    (value == null || value.trim().isEmpty)
                                    ? 'Enter at least one position'
                                    : null,
                              ),
                              const SizedBox(height: 16),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton(
                                  onPressed: _isUploading
                                      ? null
                                      : _createElection,
                                  child: _isUploading
                                      ? const SizedBox(
                                          height: 20,
                                          width: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Text('Create Election'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // Add Candidate Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Add Candidate',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),

                        // StreamBuilder for real-time elections list
                        StreamBuilder<QuerySnapshot>(
                          stream: _firestore
                              .collection('elections')
                              .orderBy('createdAt', descending: true)
                              .snapshots(),
                          builder: (context, snapshot) {
                            if (snapshot.hasError) {
                              return Text('Error: ${snapshot.error}');
                            }

                            if (!snapshot.hasData) {
                              return const Center(
                                child: CircularProgressIndicator(),
                              );
                            }

                            final elections = snapshot.data!.docs;

                            if (elections.isEmpty) {
                              return const Text(
                                'No elections available. Create one first.',
                              );
                            }

                            return DropdownButtonFormField<String>(
                              decoration: const InputDecoration(
                                labelText: 'Select Election',
                              ),
                              items: elections.map((doc) {
                                final data = doc.data() as Map<String, dynamic>;
                                return DropdownMenuItem(
                                  value: doc.id,
                                  child: Text(data['title'] ?? 'Untitled'),
                                );
                              }).toList(),
                              onChanged: (value) {
                                if (value != null) {
                                  setState(() {
                                    _selectedElection = Election(
                                      id: value,
                                      title: '',
                                      description: '',
                                      startsAt: DateTime.now(),
                                      endsAt: DateTime.now(),
                                      positions: [],
                                      candidates: [],
                                    );
                                  });
                                }
                              },
                              validator: (value) =>
                                  value == null ? 'Select an election' : null,
                            );
                          },
                        ),

                        const SizedBox(height: 12),
                        Form(
                          key: _candidateFormKey,
                          child: Column(
                            children: [
                              TextFormField(
                                controller: _candidateNameController,
                                decoration: const InputDecoration(
                                  labelText: 'Candidate Name',
                                ),
                                validator: (value) =>
                                    (value == null || value.trim().isEmpty)
                                    ? 'Enter a name'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _candidatePositionController,
                                decoration: const InputDecoration(
                                  labelText: 'Position',
                                ),
                                validator: (value) =>
                                    (value == null || value.trim().isEmpty)
                                    ? 'Enter a position'
                                    : null,
                              ),
                              const SizedBox(height: 12),

                              // Photo Upload Section
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.grey[300]!),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Candidate Photo',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Center(
                                      child: Column(
                                        children: [
                                          if (_selectedPhotoFile != null)
                                            Container(
                                              width: 150,
                                              height: 150,
                                              decoration: BoxDecoration(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                                image: DecorationImage(
                                                  image: FileImage(
                                                    _selectedPhotoFile!,
                                                  ),
                                                  fit: BoxFit.cover,
                                                ),
                                              ),
                                            )
                                          else if (_uploadedPhotoUrl != null)
                                            Container(
                                              width: 150,
                                              height: 150,
                                              decoration: BoxDecoration(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                                image: DecorationImage(
                                                  image: NetworkImage(
                                                    _uploadedPhotoUrl!,
                                                  ),
                                                  fit: BoxFit.cover,
                                                ),
                                              ),
                                            )
                                          else
                                            Container(
                                              width: 150,
                                              height: 150,
                                              decoration: BoxDecoration(
                                                color: Colors.grey[200],
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              child: const Icon(
                                                Icons.photo_camera,
                                                size: 50,
                                                color: Colors.grey,
                                              ),
                                            ),
                                          const SizedBox(height: 12),
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              ElevatedButton.icon(
                                                onPressed: _isUploading
                                                    ? null
                                                    : _showPhotoPickerDialog,
                                                icon: const Icon(
                                                  Icons.add_photo_alternate,
                                                ),
                                                label: const Text(
                                                  'Select Photo',
                                                ),
                                              ),
                                              if (_selectedPhotoFile !=
                                                  null) ...[
                                                const SizedBox(width: 8),
                                                IconButton(
                                                  onPressed: () {
                                                    setState(() {
                                                      _selectedPhotoFile = null;
                                                      _uploadedPhotoUrl = null;
                                                    });
                                                  },
                                                  icon: const Icon(
                                                    Icons.clear,
                                                    color: Colors.red,
                                                  ),
                                                  tooltip: 'Remove photo',
                                                ),
                                              ],
                                            ],
                                          ),
                                          if (_isUploading &&
                                              _uploadProgress > 0)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: 8,
                                              ),
                                              child: Column(
                                                children: [
                                                  LinearProgressIndicator(
                                                    value: _uploadProgress,
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    'Uploading: ${(_uploadProgress * 100).toStringAsFixed(0)}%',
                                                  ),
                                                ],
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _candidateBioController,
                                decoration: const InputDecoration(
                                  labelText: 'Bio',
                                ),
                                validator: (value) =>
                                    (value == null || value.trim().isEmpty)
                                    ? 'Enter a short bio'
                                    : null,
                                maxLines: 2,
                              ),
                              const SizedBox(height: 16),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton(
                                  onPressed: (_isUploading || _isLoading)
                                      ? null
                                      : _addCandidate,
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                  ),
                                  child: _isUploading
                                      ? const SizedBox(
                                          height: 20,
                                          width: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Text('Add Candidate'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // Voter Reports Section
                const Text(
                  'Voter Reports',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),

                StreamBuilder<QuerySnapshot>(
                  stream: _firestore.collection('elections').snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Text('Error: ${snapshot.error}');
                    }

                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    final elections = snapshot.data!.docs;

                    if (elections.isEmpty) {
                      return const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('No elections created yet.'),
                        ),
                      );
                    }

                    return Column(
                      children: elections.map((doc) {
                        final electionData = doc.data() as Map<String, dynamic>;
                        final electionId = doc.id;

                        return FutureBuilder<List<VoterReportRow>>(
                          future: _getVoterReport(electionId),
                          builder: (context, reportSnapshot) {
                            if (!reportSnapshot.hasData) {
                              return const ExpansionTile(
                                title: Text('Loading...'),
                                children: [],
                              );
                            }

                            final report = reportSnapshot.data!;
                            final votedCount = report
                                .where((row) => row.status == 'Voted')
                                .length;

                            return ExpansionTile(
                              title: Text(electionData['title'] ?? 'Untitled'),
                              subtitle: Text(
                                '$votedCount/${report.length} voted',
                              ),
                              children: report.map((row) {
                                return ListTile(
                                  title: Text(row.name),
                                  subtitle: Text(
                                    'ID: ${row.registrationNumber}',
                                  ),
                                  trailing: Chip(
                                    label: Text(row.status),
                                    backgroundColor: row.status == 'Voted'
                                        ? Colors.green[100]
                                        : Colors.grey[300],
                                  ),
                                );
                              }).toList(),
                            );
                          },
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
    );
  }

  Future<List<VoterReportRow>> _getVoterReport(String electionId) async {
    try {
      // Get all users
      final usersSnapshot = await _firestore.collection('users').get();
      final users = usersSnapshot.docs;

      // Get votes for this election
      final votesSnapshot = await _firestore
          .collection('elections')
          .doc(electionId)
          .collection('votes')
          .get();

      final votedUserIds = votesSnapshot.docs.map((doc) => doc.id).toSet();

      return users.map((userDoc) {
        final userData = userDoc.data();
        final userId = userDoc.id;
        final hasVoted = votedUserIds.contains(userId);

        return VoterReportRow(
          name: userData['name'] ?? 'Unknown',
          registrationNumber: userData['registrationNumber'] ?? 'N/A',
          status: hasVoted ? 'Voted' : 'Not Voted',
        );
      }).toList();
    } catch (e) {
      debugPrint('Error getting voter report: $e');
      return [];
    }
  }
}

// ✅ IMPORTANT: VoterReportRow class must be here at the bottom of the file
class VoterReportRow {
  final String name;
  final String registrationNumber;
  final String status;

  VoterReportRow({
    required this.name,
    required this.registrationNumber,
    required this.status,
  });
}
