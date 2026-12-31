const appDisplayName = 'ICE Code Mobile';
// Local builds default to the development version in pubspec.yaml.
const appBuild = String.fromEnvironment(
  'ICE_APP_BUILD',
  defaultValue: '0.2.0+2',
);
