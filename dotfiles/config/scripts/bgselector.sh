#!/usr/bin/env bash

WALL_DIR="$HOME/Pictures/Wallpapers"
CACHE_DIR="$HOME/.cache/thumbnails/bgselector"
CACHE_INDEX="$CACHE_DIR/.index"

mkdir -p "$CACHE_DIR"

# Sin ImageMagick no hay miniaturas y rofi abre vacío (pantalla negra)
if ! command -v magick >/dev/null; then
    notify-send -u critical "Selector de fondos" "Falta ImageMagick: sudo pacman -S imagemagick"
    exit 1
fi

# Build current wallpaper index
current_index=$(mktemp)
find "$WALL_DIR" -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.gif' -o -iname '*.bmp' -o -iname '*.tiff' -o -iname '*.avif' \
    -o -iname '*.mp4' -o -iname '*.webm' -o -iname '*.mkv' -o -iname '*.mov' -o -iname '*.m4v' -o -iname '*.avi' \) -printf '%p\n' | sort > "$current_index"

# Clean orphaned cache files
if [ -f "$CACHE_INDEX" ]; then
    while read -r cached_path; do
        if [ ! -f "$cached_path" ]; then
            rel_path="${cached_path#$WALL_DIR/}"
            cache_name="${rel_path//\//_}"
            cache_name="${cache_name%.*}.jpg"
            rm -f "$CACHE_DIR/$cache_name"
        fi
    done < "$CACHE_INDEX"
fi

# Generate thumbnails with validation
progress_file=$(mktemp)
touch "$progress_file"

# Use all available CPU cores for parallel processing
max_jobs=$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)
job_count=0

# Create list of images that need thumbnails
to_generate=$(mktemp)
while read -r img; do
    rel_path="${img#$WALL_DIR/}"
    cache_name="${rel_path//\//_}"
    cache_name="${cache_name%.*}.jpg"
    cache_file="$CACHE_DIR/$cache_name"
    
    [ -f "$cache_file" ] || echo "$img" >> "$to_generate"
done < "$current_index"

# Process images in parallel
generate_thumbnail() {
    local img="$1"
    local cache_dir="$2"
    local wall_dir="$3"
    local progress="$4"
    
    local rel_path="${img#$wall_dir/}"
    local cache_name="${rel_path//\//_}"
    cache_name="${cache_name%.*}.jpg"
    local cache_file="$cache_dir/$cache_name"
    
    # Optimized magick with faster settings:
    # -define jpeg:size= hints decoder to not decode full res
    # -filter Triangle is faster than default Lanczos
    # -limit memory/map constrains resource usage per job
    # Fondos en movimiento (GIF y video): miniatura con un ícono de "play" encima
    local play=(-fill 'rgba(0,0,0,0.55)' -draw 'circle 165,270 165,232'
                -fill 'rgba(255,255,255,0.92)' -draw 'polygon 153,250 153,290 188,270')
    if [[ "${img,,}" =~ \.(mp4|webm|mkv|mov|m4v|avi)$ ]]; then
        { ffmpeg -loglevel error -ss 1 -i "$img" -frames:v 1 -f image2pipe -vcodec png - </dev/null ||
          ffmpeg -loglevel error -i "$img" -frames:v 1 -f image2pipe -vcodec png - </dev/null; } |
        magick - -filter Triangle -strip \
            -thumbnail 330x540^ -gravity center -extent 330x540 +repage \
            "${play[@]}" -quality 80 "$cache_file" 2>/dev/null
    elif [[ "${img,,}" =~ \.gif$ ]]; then
        magick "$img[0]" -define jpeg:size=660x1080 -filter Triangle -strip \
            -thumbnail 330x540^ -gravity center -extent 330x540 +repage \
            "${play[@]}" -quality 80 "$cache_file" 2>/dev/null
    else
        magick "$img" -define jpeg:size=660x1080 -filter Triangle -strip \
            -thumbnail 330x540^ -gravity center -extent 330x540 \
            -quality 80 +repage "$cache_file" 2>/dev/null
    fi
    [ -f "$cache_file" ] && echo "1" >> "$progress"
}
export -f generate_thumbnail

# Use xargs for efficient parallel execution if available, fallback to bash loop
if command -v xargs >/dev/null 2>&1 && [ -s "$to_generate" ]; then
    cat "$to_generate" | xargs -P "$max_jobs" -I {} bash -c \
        'generate_thumbnail "$1" "$2" "$3" "$4"' _ {} "$CACHE_DIR" "$WALL_DIR" "$progress_file"
elif [ -s "$to_generate" ]; then
    # Fallback: manual parallel with all cores
    while read -r img; do
        generate_thumbnail "$img" "$CACHE_DIR" "$WALL_DIR" "$progress_file" &
        ((job_count++))
        if [ $((job_count % max_jobs)) -eq 0 ]; then
            wait -n 2>/dev/null || wait
        fi
    done < "$to_generate"
    wait
fi

rm -f "$to_generate"

total_generated=$(wc -l < "$progress_file" 2>/dev/null || echo 0)
[ $total_generated -gt 0 ] && echo "Generated $total_generated thumbnails" || echo "Cache up to date"
rm -f "$progress_file"

# Update cache index
mv "$current_index" "$CACHE_INDEX"

# Build rofi list
rofi_input=$(mktemp)
while read -r img; do
    rel_path="${img#$WALL_DIR/}"
    cache_name="${rel_path//\//_}"
    cache_name="${cache_name%.*}.jpg"
    cache_file="$CACHE_DIR/$cache_name"
    
    [ -f "$cache_file" ] && printf '%s\000icon\037%s\n' "$rel_path" "$cache_file"
done < "$CACHE_INDEX" > "$rofi_input"

# Show rofi and get selection
selected=$(rofi -dmenu -show-icons -config "$HOME/.config/rofi/bgselector/style.rasi" < "$rofi_input")
rm "$rofi_input"

# Apply wallpaper
if [ -n "$selected" ]; then
    selected_path="$WALL_DIR/$selected"
    if [ -f "$selected_path" ]; then
        # wallpaper.sh decide si es imagen/GIF (awww) o video (mpvpaper) y sincroniza el tema
        "$HOME/.config/scripts/wallpaper.sh" set "$selected_path"
    fi
fi