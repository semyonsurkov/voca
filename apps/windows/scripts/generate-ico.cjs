const fs = require('fs');
const path = require('path');
const toIco = require('to-ico');

const iconsDir = path.join(__dirname, '../src-tauri/icons');

// Source PNG files for different sizes
const sourceFiles = [
  path.join(iconsDir, '32x32.png'),
  path.join(iconsDir, '128x128.png'),
  path.join(iconsDir, '128x128@2x.png'), // 256x256
].filter(file => fs.existsSync(file));

async function generateIco() {
  if (sourceFiles.length === 0) {
    console.error('No source PNG files found. Run convert-icon.cjs first.');
    return;
  }

  const buffers = sourceFiles.map(file => fs.readFileSync(file));
  const buffer = await toIco(buffers);
  fs.writeFileSync(path.join(iconsDir, 'icon.ico'), buffer);
  console.log('✓ Generated icon.ico');

  console.log('\nICO file generated successfully!');
}

generateIco().catch(console.error);
