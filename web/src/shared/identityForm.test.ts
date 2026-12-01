import { describe, expect, it } from 'vitest';
import { identityFields, identityOptions, identityProblem, isDate, signUpBody } from './identityForm';
import { UK, type Market } from './market';

// A made-up market asking for an ID number, a document choice and a date of birth; not a real pack.
const other: Market = {
  ...UK, code: 'zz',
  identity: {
    individual: [
      { name: 'documentType', label: 'Document', pattern: 'CC|CE', hint: 'must be CC or CE', sensitive: false },
      { name: 'documentNumber', label: 'Document number', pattern: '\\d{6,10}', hint: 'must be 6 to 10 digits', sensitive: true },
      { name: 'dateOfBirth', label: 'Date of birth', pattern: '\\d{4}-\\d{2}-\\d{2}', hint: 'must be a date', sensitive: false },
    ],
    business: [{ name: 'nit', label: 'NIT', pattern: '\\d{9}-?\\d', hint: 'must be 9 digits and a check digit', sensitive: true }],
  },
};

describe('UK sign-up, as before', () => {
  it('asks for nothing beyond name and e-mail and sends the same request', () => {
    expect(identityFields('INDIVIDUAL', UK)).toEqual([]);
    expect(identityFields('BUSINESS', UK)).toEqual([]);
    expect(JSON.stringify(signUpBody({ name: 'Asha Patel', email: 'asha@example.com', customerType: 'INDIVIDUAL' }, { taxId: 'x' }, UK)))
      .toBe('{"name":"Asha Patel","email":"asha@example.com","customerType":"INDIVIDUAL"}');
  });
});

describe('another market', () => {
  it('asks a person and a business for different fields', () => {
    expect(identityFields('INDIVIDUAL', other).map((f) => f.name)).toEqual(['documentType', 'documentNumber', 'dateOfBirth']);
    expect(identityFields('BUSINESS', other).map((f) => f.name)).toEqual(['nit']);
  });

  it('sends only the fields for that customer type, trimmed', () => {
    expect(signUpBody({ name: 'Ana Gómez', email: 'ana@example.com', customerType: 'INDIVIDUAL' },
      { documentType: 'CC', documentNumber: ' 1023456789 ', dateOfBirth: '1990-04-01', nit: '9001234567' }, other))
      .toEqual({ name: 'Ana Gómez', email: 'ana@example.com', customerType: 'INDIVIDUAL',
        identity: { documentType: 'CC', documentNumber: '1023456789', dateOfBirth: '1990-04-01' } });
  });

  it('checks each field and never echoes the value', () => {
    const [type, number, dob] = identityFields('INDIVIDUAL', other);
    expect(identityOptions(type)).toEqual(['CC', 'CE']);
    expect(identityOptions(number)).toBeNull();
    expect(isDate(dob)).toBe(true);
    expect(identityProblem(number, '12')).toBe('must be 6 to 10 digits');
    expect(identityProblem(number, '')).toBe('is required');
    expect(identityProblem(number, '1023456789')).toBeNull();
  });
});
