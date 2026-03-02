#!/bin/bash
# 🧹 Universal Smart App Uninstaller v7
# Handles APT, SNAP, FLATPAK, manual apps, and logs actions
# Now with multi-selection support!

LOGFILE="$HOME/smart-remove.log"

clear
echo "=============================="
echo "   🧹 Smart App Uninstaller   "
echo "=============================="

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOGFILE"
}

# Function to expand ranges like "1-5" into "1 2 3 4 5"
expand_range() {
    local range="$1"
    if [[ "$range" =~ ^([0-9]+)-([0-9]+)$ ]]; then
        local start="${BASH_REMATCH[1]}"
        local end="${BASH_REMATCH[2]}"
        seq "$start" "$end"
    else
        echo "$range"
    fi
}

# Function to process a single item removal
remove_item() {
    local target_line="$1"
    local app_search="$2"
    
    log "Processing: $target_line (search term: $app_search)"

    # Check if it's a Flatpak (contains |)
    if [[ "$target_line" == *"|"* ]]; then
        target=$(echo "$target_line" | cut -d'|' -f1)
        app_name=$(echo "$target_line" | cut -d'|' -f2)
        echo "🎯 Found in Flatpak — removing $app_name..."
        echo "   Application ID: $target"
        log "Detected as Flatpak app: $target ($app_name)"
        flatpak uninstall -y "$target" && log "✓ Removed Flatpak: $target" || log "✗ Failed to remove Flatpak: $target"
        return
    fi

    # Extract target (could be package name or file path)
    target="$target_line"

    # Check if it's a Snap
    if snap list 2>/dev/null | awk '{print $1}' | grep -qx "$target"; then
        echo "⚙️  Found in Snap — removing $target..."
        log "Detected as Snap package: $target"
        sudo snap remove "$target" && log "✓ Removed Snap: $target" || log "✗ Failed to remove Snap: $target"
        return
    fi

    # Check if it's an APT package (more robust check)
    if dpkg -l "$target" 2>/dev/null | grep -q "^ii"; then
        echo "🧩 Found in APT — removing $target..."
        log "Detected as APT package: $target"
        sudo apt remove --purge -y "$target" && log "✓ Removed APT: $target" || log "✗ Failed to remove APT: $target"
        return
    fi

    # Check if it's a .desktop file
    if [[ "$target" == *".desktop" ]] && [[ -f "$target" ]]; then
        echo "🖥️  Found .desktop launcher: $target"
        rm -v "$target" && log "✓ Removed launcher: $target" || log "✗ Failed to remove launcher: $target"
        return
    fi

    # Unknown source
    echo "❓ Unknown package source for: $target"
    echo "   Attempting APT removal anyway..."
    sudo apt remove --purge -y "$target" 2>/dev/null && log "✓ Removed (APT fallback): $target" || log "✗ Could not remove: $target"
}

while true; do
    read -p "Enter the app name you see (e.g. chrome, vlc, kanban board): " app
    echo
    echo "🔍 Searching for installed apps matching '$app'..."
    echo

    apt_matches=$(dpkg -l 2>/dev/null | grep -i "$app" | grep "^ii" | awk '{print $2}' | sort -u)
    snap_matches=$(snap list 2>/dev/null | grep -i "$app" | awk '{print $1}' | sort -u)
    
    # Use --columns to get reliable tab-separated output
    flatpak_matches=$(flatpak list --app --columns=application,name 2>/dev/null | grep -i "$app" | awk -F'\t' '{print $1"|"$2}' | sort -u)
    
    desktop_matches=$(grep -ril "$app" /usr/share/applications ~/.local/share/applications 2>/dev/null | sort -u)

    # Combine all matches
    all_matches=""
    [ -n "$snap_matches" ] && all_matches+="$snap_matches"$'\n'
    [ -n "$flatpak_matches" ] && all_matches+="$flatpak_matches"$'\n'
    [ -n "$apt_matches" ] && all_matches+="$apt_matches"$'\n'
    [ -n "$desktop_matches" ] && all_matches+="$desktop_matches"$'\n'
    all_matches=$(echo "$all_matches" | grep -v '^$' | sort -u)

    if [ -z "$all_matches" ]; then
        echo "❌ No installed apps found matching '$app'."
        echo "Try a shorter name (e.g. 'image', 'gimp', 'kanban')."
        echo
        read -p "Would you like to try again? (y/n): " choice
        [[ "$choice" =~ ^[Yy]$ ]] && continue || { echo "Exiting."; exit 0; }
    fi

    # Store matches in array for indexed access
    mapfile -t matches_array <<< "$all_matches"
    total_count="${#matches_array[@]}"

    echo "✅ Found matching items:"
    # Display with proper formatting
    echo "$all_matches" | while IFS='|' read -r col1 col2; do
        if [ -n "$col2" ]; then
            # Flatpak entry: col1=AppID, col2=Name
            echo "$col2 ($col1)"
        else
            echo "$col1"
        fi
    done | nl -w2 -s'. '
    
    echo
    echo "💡 You can select multiple items:"
    echo "   - Single: 5"
    echo "   - Multiple: 1,3,5 or 1 3 5"
    echo "   - Range: 1-5"
    echo "   - All: all"
    read -p "Enter your selection: " selection

    # Handle "all" selection
    if [[ "$selection" =~ ^[Aa][Ll][Ll]$ ]]; then
        selection=$(seq 1 "$total_count" | tr '\n' ' ')
    fi

    # Parse selection (handle commas, spaces, ranges)
    selection=$(echo "$selection" | tr ',' ' ')
    selected_nums=()
    for item in $selection; do
        if [[ "$item" =~ ^[0-9]+-[0-9]+$ ]]; then
            # It's a range
            expanded=$(expand_range "$item")
            selected_nums+=($expanded)
        elif [[ "$item" =~ ^[0-9]+$ ]]; then
            selected_nums+=("$item")
        fi
    done

    # Remove duplicates and sort
    selected_nums=($(printf '%s\n' "${selected_nums[@]}" | sort -nu))

    if [ "${#selected_nums[@]}" -eq 0 ]; then
        echo "⚠️  No valid selections. Try again."
        continue
    fi

    echo
    echo "📋 Will remove ${#selected_nums[@]} item(s):"
    for num in "${selected_nums[@]}"; do
        if [ "$num" -ge 1 ] && [ "$num" -le "$total_count" ]; then
            idx=$((num - 1))
            item="${matches_array[$idx]}"
            # Display formatted
            if [[ "$item" == *"|"* ]]; then
                app_name=$(echo "$item" | cut -d'|' -f2)
                echo "  $num. $app_name"
            else
                echo "  $num. $item"
            fi
        fi
    done
    echo
    read -p "Proceed with removal? (y/n): " confirm
    
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        echo "❌ Cancelled."
        continue
    fi

    echo
    echo "🚀 Starting removal process..."
    echo "================================"
    
    # Process each selection
    for num in "${selected_nums[@]}"; do
        if [ "$num" -ge 1 ] && [ "$num" -le "$total_count" ]; then
            idx=$((num - 1))
            target_line="${matches_array[$idx]}"
            echo
            echo "[$num/$total_count] Processing: $target_line"
            echo "---"
            remove_item "$target_line" "$app"
        else
            echo "⚠️  Skipping invalid number: $num"
        fi
    done

    # After all removals, run APT cleanup if any APT packages were removed
    if dpkg -l 2>/dev/null | grep -i "$app" | grep -q "^rc"; then
        echo
        echo "🧹 Cleaning up APT..."
        sudo apt autoremove -y
        sudo apt clean
        log "APT cleanup completed"
    fi

    echo
    echo "================================"
    echo "🧭 Searching for leftover folders..."
    possible_dirs=(
        "/opt"
        "/usr/local"
        "$HOME/.local/share"
        "$HOME/.config"
        "$HOME/.cache"
        "$HOME/snap"
        "$HOME/.var/app"
    )

    found_dirs=""
    for dir in "${possible_dirs[@]}"; do
        if [ -d "$dir" ]; then
            found=$(find "$dir" -maxdepth 3 -type d -iname "*$app*" 2>/dev/null)
            [ -n "$found" ] && found_dirs+="$found"$'\n'
        fi
    done

    if [ -n "$found_dirs" ]; then
        echo
        echo "📂 Found possible related folders:"
        echo "$found_dirs" | grep -v '^$' | nl -w2 -s'. '
        read -p "Do you want to delete these folders? (y/n): " del
        if [[ "$del" =~ ^[Yy]$ ]]; then
            echo "$found_dirs" | grep -v '^$' | while read -r folder; do
                sudo rm -rf "$folder" && echo "  ✓ Removed: $folder"
            done
            echo "✅ Folders removed."
            log "Removed folders: $found_dirs"
        else
            echo "⚠️  Skipped folder deletion."
            log "Skipped folders: $found_dirs"
        fi
    else
        echo "No related folders found."
    fi

    echo
    echo "✅ Uninstallation process complete."
    log "Completed removal for '$app'"
    break
done
