import type { ShipTo } from './cart';

// What checkout needs before it opens Stripe: the date the signs are needed,
// an email to reach the shopper and an address to ship to, in any country. One problem per field, in page order, each
// keyed by the field's label (the Pret UI FormIssue targetPath) and by the
// cart key the page uses to find the field.

export interface CheckoutProblem {
  key: 'neededBy' | 'email' | keyof ShipTo;
  targetPath: string;
  severity: 'error';
  message: string;
}

export const FIELD_LABELS = {
  neededBy: 'Needed on site by',
  email: 'Email for this order',
  name: 'Recipient name',
  line1: 'Street address',
  city: 'City',
  state: 'State / region',
  zip: 'ZIP code',
} as const;

const EMAIL = /^\S+@\S+\.\S+$/;
// letters, digits, spaces and hyphens: 50450, 78701-1234 and SW1A 1AA all pass
const POSTCODE = /^[A-Za-z0-9][A-Za-z0-9 -]{1,9}$/;
const US_ZIP = /^\d{5}(-\d{4})?$/;
// US states, DC and territories, by code or name: a ZIP for one of them must be 5 digits or ZIP+4
const US_STATES = new Set([
  ...'al ak az ar ca co ct de dc fl ga hi id il in ia ks ky la me md ma mi mn ms mo mt ne nv nh nj nm ny nc nd oh ok or pa ri sc sd tn tx ut vt va wa wv wi wy pr gu vi as mp'.split(
    ' ',
  ),
  ...'alabama|alaska|arizona|arkansas|california|colorado|connecticut|delaware|district of columbia|florida|georgia|hawaii|idaho|illinois|indiana|iowa|kansas|kentucky|louisiana|maine|maryland|massachusetts|michigan|minnesota|mississippi|missouri|montana|nebraska|nevada|new hampshire|new jersey|new mexico|new york|north carolina|north dakota|ohio|oklahoma|oregon|pennsylvania|rhode island|south carolina|south dakota|tennessee|texas|utah|vermont|virginia|washington|west virginia|wisconsin|wyoming|puerto rico|guam'.split(
    '|',
  ),
]);

function problem(
  key: CheckoutProblem['key'],
  message: string,
): CheckoutProblem {
  let label = FIELD_LABELS[key as keyof typeof FIELD_LABELS];
  return {
    key,
    targetPath: label.includes(' ') ? `"${label}"` : label,
    severity: 'error',
    message,
  };
}

export function emailProblem(email: string) {
  let e = email.trim();
  if (!e) return 'Enter your email.';
  return EMAIL.test(e) ? undefined : 'Enter an email like name@company.com.';
}

export function checkoutProblems(
  neededBy: string,
  email: string,
  ship: ShipTo,
): CheckoutProblem[] {
  let list: CheckoutProblem[] = [];
  if (!neededBy.trim())
    list.push(
      problem('neededBy', 'Choose the date the signs are needed on site.'),
    );
  let mail = emailProblem(email);
  if (mail) list.push(problem('email', mail));
  if (!ship.name.trim())
    list.push(problem('name', 'Enter who receives the signs.'));
  if (!ship.line1.trim())
    list.push(problem('line1', 'Enter the street address.'));
  if (!ship.city.trim()) list.push(problem('city', 'Enter the city.'));
  if (!ship.state.trim())
    list.push(problem('state', 'Enter the state or region.'));
  let zip = ship.zip.trim();
  if (!zip) list.push(problem('zip', 'Enter the ZIP code.'));
  else if (!POSTCODE.test(zip))
    list.push(
      problem(
        'zip',
        'Enter the ZIP code with letters and numbers only, like 50450.',
      ),
    );
  else if (US_STATES.has(ship.state.trim().toLowerCase()) && !US_ZIP.test(zip))
    list.push(
      problem('zip', 'Enter a 5-digit ZIP code, like 78701 or 78701-1234.'),
    );
  return list;
}
