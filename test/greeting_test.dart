import 'package:agent44/agent44.dart';
import 'package:agent44/src/ui/common.dart' show greetingWaves, plainGreeting;
import 'package:flutter_test/flutter_test.dart';

void main() {
  const strings = Agent44Strings();
  test('plainGreeting drops emoji and ends the greeting with "!"', () {
    expect(plainGreeting('Hi there 👋', strings), 'Hi there!');
    expect(plainGreeting('Hello 👋🏽!', strings), 'Hello!');
    expect(plainGreeting('Welcome to Akmi 🇬🇧', strings), 'Welcome to Akmi!');
    expect(plainGreeting('Hey 👨‍👩‍👧 there', strings), 'Hey there!');
    expect(plainGreeting('Hi ☀️ friend 😀', strings), 'Hi friend!');
    expect(plainGreeting('How are you?', strings), 'How are you?', reason: 'its own punctuation stays');
    expect(plainGreeting('Hi there.', strings), 'Hi there.');
    expect(plainGreeting('Bonjour à tous', strings), 'Bonjour à tous!', reason: 'accents are kept');
    expect(plainGreeting('こんにちは', strings), 'こんにちは!');
  });

  test('plainGreeting falls back to the default greeting', () {
    expect(plainGreeting('', strings), 'Hi there!');
    expect(plainGreeting('👋', strings), 'Hi there!');
    expect(plainGreeting('👋', const Agent44Strings(homeGreeting: 'Bonjour.')), 'Bonjour.');
  });

  test('the waving hand follows a greeting that had 👋, or the default one', () {
    expect(greetingWaves('Hi there 👋'), isTrue);
    expect(greetingWaves('Hello 👋🏽!'), isTrue);
    expect(greetingWaves(''), isTrue);
    expect(greetingWaves('Welcome to Akmi'), isFalse);
    expect(greetingWaves('Hi ☀️ friend'), isFalse);
  });
}
