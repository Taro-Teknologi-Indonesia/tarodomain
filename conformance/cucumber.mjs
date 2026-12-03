// Settings: BASE_URL (default http://localhost:8080) and MODE, strong or
// eventual, which picks the scenarios tagged @strong or @eventual.
// `npm run check` dry-runs every scenario, whatever MODE says.
const dryRun = process.argv.includes('--dry-run');
const mode = process.env.MODE;
if (!dryRun && mode !== 'strong' && mode !== 'eventual') {
  throw new Error('MODE must be strong or eventual');
}

export default {
  paths: ['features/**/*.feature'],
  import: ['steps/**/*.ts'],
  tags: dryRun ? '@strong or @eventual' : `@${mode}`,
  format: ['progress-bar', 'summary'],
  strict: true,
};
