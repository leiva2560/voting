import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'dashboard_screen.dart';
import 'admin/admin_panel_screen.dart';
import 'registration_screen.dart';

import 'package:firebase_auth/firebase_auth.dart' as firebase_auth;

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _registrationController = TextEditingController();
  final _passwordController = TextEditingController();
  String? _errorText;
  bool _isLoading = false;

  // Firebase instances
  final firebase_auth.FirebaseAuth _auth = firebase_auth.FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn();

  @override
  void dispose() {
    _registrationController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final registrationNumber = _registrationController.text.trim();
    final password = _passwordController.text;

    setState(() {
      _isLoading = true;
      _errorText = null;
    });

    try {
      // First, find user by registration number in Firestore
      final userQuery = await _firestore
          .collection('users')
          .where('registrationNumber', isEqualTo: registrationNumber)
          .limit(1)
          .get();

      if (userQuery.docs.isEmpty) {
        if (mounted) {
          setState(() {
            _errorText = 'Registration number not found.';
            _isLoading = false;
          });
        }
        return;
      }

      final userDoc = userQuery.docs.first;
      final userEmail = userDoc['email'] as String;

      // Sign in with email and password
      final firebase_auth.UserCredential userCredential = await _auth.signInWithEmailAndPassword(
        email: userEmail,
        password: password,
      );

      // Get the user data from Firestore
      final userData = userDoc.data();
      final isAdmin = userData['role'] == 'admin';

      if (!mounted) return;

      // Navigate based on role - passing firebase_auth.User
      if (isAdmin) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => AdminPanelScreen(currentUser: userCredential.user!),
          ),
        );
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => ElectionDashboardScreen(currentUser: userCredential.user!),
          ),
        );
      }
    } on firebase_auth.FirebaseAuthException catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          switch (e.code) {
            case 'user-not-found':
              _errorText = 'No user found with this registration number.';
              break;
            case 'wrong-password':
              _errorText = 'Incorrect password. Please try again.';
              break;
            case 'invalid-email':
              _errorText = 'Invalid email format.';
              break;
            default:
              _errorText = 'Login failed: ${e.message}';
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorText = 'An error occurred. Please try again.';
        });
      }
      debugPrint('Login error: $e');
    }
  }

  Future<void> _handleForgotPassword() async {
    // First, get the registration number
    final registrationNumber = _registrationController.text.trim();
    
    if (registrationNumber.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please enter your registration number first.'),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      // Find user by registration number to get email
      final userQuery = await _firestore
          .collection('users')
          .where('registrationNumber', isEqualTo: registrationNumber)
          .limit(1)
          .get();

      if (userQuery.docs.isEmpty) {
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Registration number not found.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      final userDoc = userQuery.docs.first;
      final userEmail = userDoc['email'] as String;

      // Send password reset email
      await _auth.sendPasswordResetEmail(email: userEmail);

      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        // Show success dialog
        _showPasswordResetDialog(userEmail);
      }
      
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to send reset email: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _showPasswordResetDialog(String email) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Icon(Icons.email, size: 48, color: Colors.green),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Password Reset Email Sent!',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              'We sent a password reset link to:\n$email',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            const Text(
              'Click the link in your email to reset your password.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _isLoading = true;
      _errorText = null;
    });

    try {
      // Start Google Sign-In
      final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();

      if (googleUser == null) {
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
        }
        return; // User cancelled sign-in
      }

      // Get authentication details
      final GoogleSignInAuthentication googleAuth = await googleUser.authentication;

      // Create credential — accessToken is optional in v6, idToken is sufficient
      final credential = firebase_auth.GoogleAuthProvider.credential(
        idToken: googleAuth.idToken,
      );

      // Sign in to Firebase
      final firebase_auth.UserCredential userCredential =
          await _auth.signInWithCredential(credential);
      final firebase_auth.User? user = userCredential.user;

      if (user == null) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _errorText = 'Google sign-in failed.';
          });
        }
        return;
      }

      // Check if user already exists in Firestore
      final userDoc =
          await _firestore.collection('users').doc(user.uid).get();

      if (!userDoc.exists) {
        // New Google user — create as admin
        await _firestore.collection('users').doc(user.uid).set({
          'uid': user.uid,
          'registrationNumber': 'ADMIN',
          'name': user.displayName ?? 'Admin',
          'email': user.email,
          'role': 'admin',
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        // Existing Google user — ensure role is admin
        await _firestore.collection('users').doc(user.uid).update({
          'role': 'admin',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      if (!mounted) return;

      // Google sign-in always goes to Admin Panel
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => AdminPanelScreen(currentUser: user),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorText = 'Google sign-in failed: ${e.toString()}';
        });
      }
      debugPrint('Google Sign-In error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Secure Student Login'),
        leading: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Image.asset('assets/images/bsu_logo.png', fit: BoxFit.contain),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset('assets/images/bsu_logo.png', width: 100, height: 100),
                  const SizedBox(height: 16),
                  const Text(
                    'Login with your registration number and password.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16),
                  ),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: _registrationController,
                    decoration: InputDecoration(
                      labelText: 'Registration Number',
                      border: const OutlineInputBorder(),
                      errorText: _errorText,
                    ),
                    keyboardType: TextInputType.text,
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Enter a registration number';
                      }
                      return null;
                    },
                    onChanged: (_) {
                      if (_errorText != null) {
                        setState(() {
                          _errorText = null;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _passwordController,
                    decoration: const InputDecoration(
                      labelText: 'Password',
                      border: OutlineInputBorder(),
                    ),
                    obscureText: true,
                    validator: (value) {
                      if (value == null || value.isEmpty) return 'Enter your password';
                      return null;
                    },
                  ),
                  // Forgot Password Link
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _isLoading ? null : _handleForgotPassword,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.blue,
                      ),
                      child: const Text('Forgot Password?'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _handleLogin,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14.0),
                        child: _isLoading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Secure Login'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _isLoading ? null : _handleGoogleSignIn,
                      icon: Image.network(
                        'https://www.gstatic.com/firebasejs/ui/2.0.0/images/auth/google.svg',
                        width: 24,
                        height: 24,
                      ),
                      label: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14.0),
                        child: _isLoading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Sign in with Google'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _isLoading
                        ? null
                        : () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const RegistrationScreen(),
                              ),
                            );
                          },
                    child: const Text('Register new student account'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}