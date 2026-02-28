const sharp = require('sharp');
const fs = require('fs');
const path = require('path');

const svgPath = path.join(__dirname, '../src-tauri/icons/voca-icon.svg');
const iconsDir = path.join(__dirname, '../src-tauri/icons');

// Sizes we need
const sizes = [
  { name: '32x32.png', size: 32 },
  { name: '128x128.png', size: 128 },
  { name: '128x128@2x.png', size: 256 },
  { name: 'icon.png', size: 512 },
  // Windows Store logos
  { name: 'Square30x30Logo.png', size: 30 },
  { name: 'Square44x44Logo.png', size: 44 },
  { name: 'Square71x71Logo.png', size: 71 },
  { name: 'Square89x89Logo.png', size: 89 },
  { name: 'Square107x107Logo.png', size: 107 },
  { name: 'Square142x142Logo.png', size: 142 },
  { name: 'Square150x150Logo.png', size: 150 },
  { name: 'Square284x284Logo.png', size: 284 },
  { name: 'Square310x310Logo.png', size: 310 },
];

async function convertSvgToPng() {
  const svgBuffer = fs.readFileSync(svgPath);

  for (const { name, size } of sizes) {
    await sharp(svgBuffer)
      .resize(size, size)
      .png()
      .toFile(path.join(iconsDir, name));
    console.log(`✓ Generated ${name} (${size}x${size})`);
  }

  console.log('\nAll PNG files generated successfully!');
  console.log('\nNote: You still need to generate .ico and .icns files separately.');
  console.log('For .ico: Use https://convertio.co/ru/svg-png/ or ImageMagick');
  console.log('For .icns: Use https://cloudconvert.com/svg-to-icns on macOS');
}

convertSvgToPng().catch(console.error);
