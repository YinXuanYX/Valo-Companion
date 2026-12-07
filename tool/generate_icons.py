import os
import shutil
import subprocess
import tempfile
from PIL import Image


def _find_browser():
    env = os.environ.get('EDGE_PATH')
    if env and os.path.exists(env):
        return env
    for candidate in ('msedge', 'google-chrome', 'chromium', 'chromium-browser'):
        found = shutil.which(candidate)
        if found:
            return found
    default_win = r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
    if os.path.exists(default_win):
        return default_win
    raise FileNotFoundError('No headless Chromium/Edge binary found; set EDGE_PATH')

def generate_icons():
    # 1. Write the HTML template for Edge headless rendering
    html_content = """<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<style>
  * { margin: 0; padding: 0; box-sizing: border-box; }
  body {
    width: 1024px;
    height: 1024px;
    background: transparent;
    display: flex;
    align-items: center;
    justify-content: center;
    overflow: hidden;
  }
  .icon-container {
    width: 1024px;
    height: 1024px;
    background: #0F1923;
    display: flex;
    align-items: center;
    justify-content: center;
    position: relative;
  }
  .glow {
    position: absolute;
    width: 720px;
    height: 720px;
    background: radial-gradient(circle, rgba(255, 70, 85, 0.18) 0%, rgba(15, 25, 35, 0) 70%);
    pointer-events: none;
  }
  svg {
    width: 580px;
    height: 580px;
    filter: drop-shadow(0 10px 28px rgba(255, 70, 85, 0.4));
    position: relative;
    z-index: 1;
  }
</style>
</head>
<body>
  <div class="icon-container">
    <div class="glow"></div>
    <svg viewBox="240 0 525 435">
      <path fill="#FF4655" d="M 245.44 4.65 C 248.61 2.76 250.63 6.58 252.34 8.59 C 362.37 146.24 472.53 283.79 582.55 421.44 C 584.81 423.40 583.10 427.59 580.05 427.14 C 527.37 427.20 474.68 427.16 422.00 427.16 C 417.78 427.21 413.74 425.11 411.15 421.82 C 356.49 353.53 301.86 285.21 247.20 216.91 C 244.88 214.15 243.68 210.58 243.83 206.99 C 243.83 141.01 243.85 75.02 243.81 9.04 C 243.84 7.48 243.78 5.46 245.44 4.65 Z" />
      <path fill="#FF4655" d="M 754.32 4.33 C 756.57 3.48 759.05 5.56 758.72 7.92 C 758.80 73.93 758.71 139.94 758.76 205.95 C 758.91 209.69 758.09 213.56 755.66 216.50 C 739.05 237.28 722.42 258.05 705.81 278.82 C 703.04 282.42 698.51 284.41 693.98 284.18 C 641.65 284.13 589.31 284.21 536.98 284.14 C 533.89 284.62 532.13 280.45 534.41 278.44 C 606.98 187.65 679.61 96.89 752.22 6.12 C 752.77 5.34 753.47 4.74 754.32 4.33 Z" />
    </svg>
  </div>
</body>
</html>
"""
    with tempfile.TemporaryDirectory() as tmpdir:
        html_path = os.path.join(tmpdir, 'icon_render.html')
        with open(html_path, 'w', encoding='utf-8') as f:
            f.write(html_content)

        master_path = os.path.join(tmpdir, 'icon_master.png')
        edge_path = _find_browser()

        cmd = [
            edge_path,
            '--headless',
            '--disable-gpu',
            '--window-size=1024,1024',
            f'--screenshot={master_path}',
            f'file:///{html_path}'
        ]
        subprocess.run(cmd, check=True)
        print("Master rendered:", master_path, os.path.getsize(master_path), "bytes")

        # Load master image
        img = Image.open(master_path).convert('RGBA')
        # Crop to exact 1024x1024 if edge took browser chrome
        if img.size != (1024, 1024):
            img = img.crop((0, 0, 1024, 1024))

        # Save to assets/app_icon.png (512x512) and assets/app_icon_1024.png
        os.makedirs('assets', exist_ok=True)
        img.save('assets/app_icon_1024.png', 'PNG')
        img_512 = img.resize((512, 512), Image.Resampling.LANCZOS)
        img_512.save('assets/app_icon.png', 'PNG')

        # Output mipmaps for Android: mdpi(48), hdpi(72), xhdpi(96), xxhdpi(144), xxxhdpi(192)
        densities = {
            'mipmap-mdpi': 48,
            'mipmap-hdpi': 72,
            'mipmap-xhdpi': 96,
            'mipmap-xxhdpi': 144,
            'mipmap-xxxhdpi': 192,
        }

        res_dir = 'android/app/src/main/res'
        for folder, size in densities.items():
            target_dir = os.path.join(res_dir, folder)
            os.makedirs(target_dir, exist_ok=True)
            resized = img.resize((size, size), Image.Resampling.LANCZOS)
            target_file = os.path.join(target_dir, 'ic_launcher.png')
            resized.save(target_file, 'PNG')
            print(f"Generated {target_file} ({size}x{size})")

        # Also generate foreground for adaptive icons
        # Adaptive foreground canvas is 432x432 (or proportional), with the emblem sized within the safe circle (center 66%)
        fg_html = """<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<style>
  * { margin: 0; padding: 0; box-sizing: border-box; }
  body {
    width: 1024px;
    height: 1024px;
    background: transparent;
    display: flex;
    align-items: center;
    justify-content: center;
    overflow: hidden;
  }
  .fg-container {
    width: 1024px;
    height: 1024px;
    background: transparent;
    display: flex;
    align-items: center;
    justify-content: center;
  }
  svg {
    width: 540px;
    height: 540px;
    filter: drop-shadow(0 10px 28px rgba(255, 70, 85, 0.45));
  }
</style>
</head>
<body>
  <div class="fg-container">
    <svg viewBox="240 0 525 435">
      <path fill="#FF4655" d="M 245.44 4.65 C 248.61 2.76 250.63 6.58 252.34 8.59 C 362.37 146.24 472.53 283.79 582.55 421.44 C 584.81 423.40 583.10 427.59 580.05 427.14 C 527.37 427.20 474.68 427.16 422.00 427.16 C 417.78 427.21 413.74 425.11 411.15 421.82 C 356.49 353.53 301.86 285.21 247.20 216.91 C 244.88 214.15 243.68 210.58 243.83 206.99 C 243.83 141.01 243.85 75.02 243.81 9.04 C 243.84 7.48 243.78 5.46 245.44 4.65 Z" />
      <path fill="#FF4655" d="M 754.32 4.33 C 756.57 3.48 759.05 5.56 758.72 7.92 C 758.80 73.93 758.71 139.94 758.76 205.95 C 758.91 209.69 758.09 213.56 755.66 216.50 C 739.05 237.28 722.42 258.05 705.81 278.82 C 703.04 282.42 698.51 284.41 693.98 284.18 C 641.65 284.13 589.31 284.21 536.98 284.14 C 533.89 284.62 532.13 280.45 534.41 278.44 C 606.98 187.65 679.61 96.89 752.22 6.12 C 752.77 5.34 753.47 4.74 754.32 4.33 Z" />
    </svg>
  </div>
</body>
</html>
"""
        fg_html_path = os.path.join(tmpdir, 'icon_fg_render.html')
        with open(fg_html_path, 'w', encoding='utf-8') as f:
            f.write(fg_html)

        fg_master_path = os.path.join(tmpdir, 'icon_fg_master.png')
        cmd = [
            edge_path,
            '--headless',
            '--disable-gpu',
            '--default-background-color=00000000',
            '--window-size=1024,1024',
            f'--screenshot={fg_master_path}',
            f'file:///{fg_html_path}'
        ]
        subprocess.run(cmd, check=True)

        fg_img = Image.open(fg_master_path).convert('RGBA')
        if fg_img.size != (1024, 1024):
            fg_img = fg_img.crop((0, 0, 1024, 1024))

        # Adaptive foreground densities: 108, 162, 216, 324, 432
        fg_densities = {
            'mipmap-mdpi': 108,
            'mipmap-hdpi': 162,
            'mipmap-xhdpi': 216,
            'mipmap-xxhdpi': 324,
            'mipmap-xxxhdpi': 432,
        }
        for folder, size in fg_densities.items():
            target_dir = os.path.join(res_dir, folder)
            os.makedirs(target_dir, exist_ok=True)
            resized = fg_img.resize((size, size), Image.Resampling.LANCZOS)
            target_file = os.path.join(target_dir, 'ic_launcher_foreground.png')
            resized.save(target_file, 'PNG')
            print(f"Generated {target_file} ({size}x{size})")

    print("All icons successfully generated!")

if __name__ == '__main__':
    generate_icons()
