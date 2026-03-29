import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:razorpay_flutter/razorpay_flutter.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: LoginScreen(),
    );
  }
}

//////////////////// GOOGLE LOGIN ////////////////////

class LoginScreen extends StatelessWidget {
  final GoogleSignIn _googleSignIn = GoogleSignIn();

  Future<User?> signInWithGoogle() async {
    final account = await _googleSignIn.signIn();
    final auth = await account!.authentication;

    final credential = GoogleAuthProvider.credential(
      accessToken: auth.accessToken,
      idToken: auth.idToken,
    );

    final userCredential =
        await FirebaseAuth.instance.signInWithCredential(credential);

    return userCredential.user;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: ElevatedButton(
          child: Text("Login with Google"),
          onPressed: () async {
            await signInWithGoogle();
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => ChatScreen()),
            );
          },
        ),
      ),
    );
  }
}

//////////////////// CHAT SCREEN ////////////////////

class ChatScreen extends StatefulWidget {
  @override
  _ChatScreenState createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  TextEditingController controller = TextEditingController();
  List<Map<String, String>> messages = [];

  final String apiKey = "YOUR_OPENAI_API_KEY";

  late stt.SpeechToText speech;
  bool isListening = false;

  late Razorpay _razorpay;

  @override
  void initState() {
    super.initState();
    speech = stt.SpeechToText();
    _razorpay = Razorpay();
  }

  ////////////////// FIRESTORE SAVE //////////////////

  Future<void> saveToFirebase(String userMsg, String aiMsg) async {
    final user = FirebaseAuth.instance.currentUser;

    await FirebaseFirestore.instance
        .collection("chats")
        .doc(user!.uid)
        .collection("messages")
        .add({
      "user": userMsg,
      "ai": aiMsg,
      "time": DateTime.now(),
    });
  }

  ////////////////// AI + STREAM //////////////////

  Future<void> sendMessage(String text) async {
    if (text.isEmpty) return;

    setState(() {
      messages.add({"role": "user", "content": text});
      messages.add({"role": "assistant", "content": ""});
    });

    final response = await http.post(
      Uri.parse("https://api.openai.com/v1/chat/completions"),
      headers: {
        "Authorization": "Bearer $apiKey",
        "Content-Type": "application/json",
      },
      body: jsonEncode({
        "model": "gpt-4o-mini",
        "messages": messages,
      }),
    );

    var data = jsonDecode(response.body);
    String fullReply = data["choices"][0]["message"]["content"];

    for (int i = 0; i < fullReply.length; i++) {
      await Future.delayed(Duration(milliseconds: 10));
      setState(() {
        messages.last["content"] =
            messages.last["content"]! + fullReply[i];
      });
    }

    await saveToFirebase(text, fullReply);
  }

  ////////////////// VOICE //////////////////

  void startListening() async {
    bool available = await speech.initialize();
    if (available) {
      setState(() => isListening = true);
      speech.listen(onResult: (result) {
        controller.text = result.recognizedWords;
      });
    }
  }

  void stopListening() {
    speech.stop();
    setState(() => isListening = false);
  }

  ////////////////// PAYMENT //////////////////

  void openCheckout() {
    var options = {
      'key': 'YOUR_RAZORPAY_KEY',
      'amount': 50000,
      'name': 'My AI Pro',
      'description': 'Upgrade Plan',
    };

    _razorpay.open(options);
  }

  ////////////////// UI //////////////////

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text("My AI"),
        backgroundColor: Colors.black,
        actions: [
          IconButton(
            icon: Icon(Icons.payment),
            onPressed: openCheckout,
          )
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              children: messages.map((msg) {
                bool isUser = msg["role"] == "user";
                return Container(
                  alignment: isUser
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  padding: EdgeInsets.all(10),
                  child: Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isUser ? Colors.blue : Colors.grey[800],
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      msg["content"]!,
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),

          ////////////////// INPUT //////////////////

          Row(
            children: [
              IconButton(
                icon: Icon(Icons.mic, color: Colors.white),
                onPressed:
                    isListening ? stopListening : startListening,
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  style: TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: "Ask anything...",
                    hintStyle: TextStyle(color: Colors.grey),
                  ),
                ),
              ),
              IconButton(
                icon: Icon(Icons.send, color: Colors.white),
                onPressed: () {
                  sendMessage(controller.text);
                  controller.clear();
                },
              ),
            ],
          )
        ],
      ),
    );
  }
}
