/// The words that the status cue looks for in a status sentence. Data to match
/// on: none of it is drawn.
library;

/// A sentence with one of these is an error.
const errorKeywords = [
  'Error',
  'Could not',
  'unavailable',
  'refused',
  'Not ',
  'Unknown',
  'Too early',
  'not earlier',
  'Wrong',
  'Failed',
  'too short',
];

/// A sentence with one of these is a success.
const okKeywords = [
  '✓',
  'Connected',
  'registered',
  'matched',
  'Captured',
  'Synced',
  'Armed',
  'Done',
  'Correct',
  'Dismissed',
  'Excused',
];
