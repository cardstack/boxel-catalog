// Choreo and glimmer-motion are served to cards by the Boxel host, but the
// catalog's type check has no declarations for them yet. Declare them loosely
// here so Reverie type-checks; drop this once the catalog package ships them.
declare module 'glimmer-motion';
declare module '@cardstack/choreo';
