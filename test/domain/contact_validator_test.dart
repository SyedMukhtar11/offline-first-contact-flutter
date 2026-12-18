import 'package:contacts_manager/features/contacts/domain/entities/contact_draft.dart';
import 'package:contacts_manager/features/contacts/domain/validation/contact_validator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('name', () {
    test('is required', () {
      expect(ContactValidator.name(null), isNotNull);
      expect(ContactValidator.name('   '), isNotNull);
    });

    test('accepts unusual characters and rejects over-long input', () {
      expect(ContactValidator.name('Zoë O\'Brien-Núñez'), isNull);
      expect(ContactValidator.name('田中 太郎'), isNull);
      expect(ContactValidator.name('a' * 121), isNotNull);
    });
  });

  group('email', () {
    test('accepts valid addresses', () {
      for (final value in [
        'a@b.co',
        'first.last+tag@sub.example.com',
        'x_y-z@my-domain.org',
      ]) {
        expect(ContactValidator.email(value), isNull, reason: value);
      }
    });

    test('rejects invalid addresses', () {
      for (final value in [
        '',
        'plain',
        '@example.com',
        'a@',
        'a@b',
        'a b@example.com',
        'a@exa mple.com',
        'a@-example.com',
      ]) {
        expect(ContactValidator.email(value), isNotNull, reason: value);
      }
    });
  });

  group('phone', () {
    test('accepts common formats', () {
      for (final value in [
        '+81 965-431-3024',
        '(555) 123-4567',
        '555.123.4567',
        '0044 20 7946 0958',
      ]) {
        expect(ContactValidator.phone(value), isNull, reason: value);
      }
    });

    test('rejects letters, too few or too many digits', () {
      for (final value in ['', 'abc', '12345', '1' * 16, '555-CALL-NOW']) {
        expect(ContactValidator.phone(value), isNotNull, reason: value);
      }
    });
  });

  group('firstError', () {
    test('returns null for a valid draft', () {
      const draft = ContactDraft(
        name: 'Ada',
        email: 'ada@example.com',
        phone: '+44 20 7946 0958',
      );
      expect(ContactValidator.firstError(draft), isNull);
    });

    test('reports the first invalid field in form order', () {
      const draft = ContactDraft(name: '', email: 'bad', phone: 'bad');
      expect(ContactValidator.firstError(draft), 'Name is required');
    });
  });
}
