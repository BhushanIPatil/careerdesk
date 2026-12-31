export function loginIdentifier(value) {
  const identifier = value.trim();
  if (/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(identifier)) return { email: identifier };

  const phone = identifier.replace(/[\s()-]/g, '');
  if (/^\+?[1-9]\d{6,14}$/.test(phone)) return { phone: `+${phone.replace(/^\+/, '')}` };

  throw new Error('Enter a valid email address or mobile number with country code (for example, +919876543210).');
}

export function registrationIdentifiers({ email = '', phone = '' }) {
  if (typeof email !== 'string' || typeof phone !== 'string') throw new Error('Enter a valid email address or mobile number.');
  email = email.trim();
  phone = phone.trim();
  if (!email && !phone) throw new Error('Enter at least an email address or a mobile number.');

  /** @type {{ email?: string, phone?: string }} */
  const identifiers = {};
  if (email) {
    const login = loginIdentifier(email);
    if (!login.email) throw new Error('Enter a valid email address.');
    identifiers.email = login.email;
  }
  if (phone) {
    const login = loginIdentifier(phone);
    if (!login.phone) throw new Error('Enter a valid mobile number with country code.');
    identifiers.phone = login.phone;
  }
  return identifiers;
}
