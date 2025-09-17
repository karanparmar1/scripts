#!/bin/bash

# =============================================================================
# GitLab Subgroup Cloner
# =============================================================================
# 
# DESCRIPTION:
#   This script automatically clones all repositories from a specified GitLab
#   subgroup, handling pagination for groups with many projects and including 
#   submodule initialization.
#
# FEATURES:
#   • Automatic pagination handling for large subgroups
#   • Submodule cloning and initialization
#   • Duplicate detection (skips already cloned repos)
#   • Progress indicators and status messages
#   • Error handling for API failures
#
# SETUP:
#   1. Replace GITLAB_TOKEN with your actual token
#   2. Update GROUP to your target subgroup path
#   3. Set DEST to your desired local directory
#   4. Make executable: chmod +x clone-gitlab-subgroup.sh
#   5. Run: ./clone-gitlab-subgroup.sh
#
# EXAMPLE USAGE:
#   ./clone-gitlab-subgroup.sh
#
# =============================================================================

# =============================================================================
# CONFIGURATION
# =============================================================================

# GitLab Personal Access Token from GitLab → User Settings → Access Tokens (Required scopes: read_repository, read_api)
GITLAB_TOKEN="<YOUR_GITLAB_TOKEN_HERE>"

# GitLab subgroup path (format: parent_group/subgroup or parent/sub/subsub) 
# example: after gitlab.com/ORG-NAME/GROUP-NAME/SUB-GROUP-NAME
GROUP="ORG-NAME/GROUP-NAME/SUB-GROUP-NAME"

# Local destination directory where repositories will be cloned
# Will be created if it doesn't exist
DEST="./local-dir/content"

# Include subgroups recursively (true/false)
# If true, will clone projects from all subgroups within the specified group
INCLUDE_SUBGROUPS=true

# Maintain folder structure (true/false)
# If true, creates local folders matching GitLab subgroup structure
# If false, clones all repos into the root destination directory
MAINTAIN_STRUCTURE=true

# Skip archived repositories (true/false)
# If true, archived repositories will be discovered but not cloned
# If false, all repositories including archived ones will be cloned
SKIP_ARCHIVED=false

# Tree view only mode (true/false)
# If true, only displays the folder structure without downloading repositories
# If false, downloads repositories after showing the structure
TREE_VIEW_ONLY=false

# =============================================================================
# VALIDATION & SETUP
# =============================================================================

# Validate required dependencies
command -v curl >/dev/null 2>&1 || { echo "❌ Error: curl is required but not installed."; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "❌ Error: jq is required but not installed. Run: brew install jq"; exit 1; }

# Only validate git if we're not in tree view only mode
if [ "$TREE_VIEW_ONLY" = "false" ]; then
    command -v git >/dev/null 2>&1 || { echo "❌ Error: git is required but not installed."; exit 1; }
fi

# Validate token is set
if [ "$GITLAB_TOKEN" = "your_token_here" ]; then
    echo "❌ Error: Please set your GitLab Personal Access Token in GITLAB_TOKEN variable"
    exit 1
fi

# Create and navigate to destination directory only if not in tree view only mode
if [ "$TREE_VIEW_ONLY" = "false" ]; then
    echo "📁 Creating destination directory: $DEST"
    mkdir -p "$DEST"
    cd "$DEST" || { echo "❌ Error: Cannot access directory $DEST"; exit 1; }
fi

# =============================================================================
# REPOSITORY DISCOVERY & COUNTING
# =============================================================================

echo "🚀 Starting to discover repositories from GitLab subgroup: $GROUP"
if [ "$TREE_VIEW_ONLY" = "false" ]; then
    echo "📍 Destination: $(pwd)"
fi
if [ "$INCLUDE_SUBGROUPS" = "true" ]; then
    echo "🔄 Including subgroups recursively"
fi
if [ "$MAINTAIN_STRUCTURE" = "true" ] && [ "$TREE_VIEW_ONLY" = "false" ]; then
    echo "📁 Maintaining GitLab folder structure"
fi
if [ "$SKIP_ARCHIVED" = "true" ]; then
    echo "🗃️  Skipping archived repositories"
fi
if [ "$TREE_VIEW_ONLY" = "true" ]; then
    echo ""
    echo "🌳 Tree view only mode - no downloads"
fi
echo ""

# Function to get subgroups of a group
get_subgroups() {
    local group_path="$1"
    local subgroups=()
    local page=1
    
    while :; do
        local api_response=$(curl -s --header "PRIVATE-TOKEN: $GITLAB_TOKEN" \
            "https://gitlab.com/api/v4/groups/$(echo "$group_path" | sed 's#/#%2F#g')/subgroups?per_page=100&page=$page")
        
        if [ $? -ne 0 ]; then
            echo "❌ Error: Failed to fetch subgroups from GitLab API for group: $group_path"
            return 1
        fi
        
        local groups=$(echo "$api_response" | jq -r '.[].full_path' 2>/dev/null)
        
        if [ $? -ne 0 ]; then
            echo "❌ Error: Invalid response from GitLab API for subgroups: $group_path"
            return 1
        fi
        
        if [ -z "$groups" ] || [ "$groups" = "null" ]; then
            break
        fi

        while IFS= read -r group; do
            [ -z "$group" ] && continue
            subgroups+=("$group")
        done <<< "$groups"

        page=$((page + 1))
    done
    
    FOUND_SUBGROUPS=("${subgroups[@]}")
    return 0
}

# Function to get direct projects from a group (not including subgroups)
get_direct_projects_from_group() {
    local group_path="$1"
    local projects=()
    local page=1
    local inactive_count=0
    
    while :; do
        # Fetch projects from GitLab API with pagination (include_subgroups=false for direct projects only)
        local api_response=$(curl -s --header "PRIVATE-TOKEN: $GITLAB_TOKEN" \
            "https://gitlab.com/api/v4/groups/$(echo "$group_path" | sed 's#/#%2F#g')/projects?per_page=100&page=$page&include_subgroups=false")
        
        if [ $? -ne 0 ]; then
            echo "❌ Error: Failed to fetch repositories from GitLab API for group: $group_path"
            return 1
        fi
        
        # Extract project information (SSH URL, namespace path, and archived status)
        local project_data=$(echo "$api_response" | jq -r '.[] | "\(.ssh_url_to_repo)|\(.namespace.full_path)|\(.archived // false)"' 2>/dev/null)
        
        if [ $? -ne 0 ]; then
            echo "❌ Error: Invalid response from GitLab API for group: $group_path"
            return 1
        fi
        
        if [ -z "$project_data" ] || [ "$project_data" = "null" ]; then
            break
        fi

        while IFS= read -r line; do
            [ -z "$line" ] && continue
            
            # Check if project is archived/inactive
            local archived=$(echo "$line" | cut -d'|' -f3)
            if [ "$archived" = "true" ]; then
                inactive_count=$((inactive_count + 1))
            fi
            
            projects+=("$line")
        done <<< "$project_data"

        page=$((page + 1))
    done
    
    FOUND_PROJECTS=("${projects[@]}")
    INACTIVE_COUNT=$inactive_count
    return 0
}

# Variables to track structure for tree display
GROUP_STRUCTURE_DATA=""
GROUP_COUNTS_DATA=""

# Recursive function to discover all groups and their projects
discover_groups_and_projects() {
    local group_path="$1"
    local relative_path="$2"  # Path relative to the main group
    local depth="$3"          # Depth for tree display
    
    echo " 📁 Scanning group: $group_path"
    
    # Get direct projects from this group
    if get_direct_projects_from_group "$group_path"; then
        local project_count=${#FOUND_PROJECTS[@]}
        local inactive_count=$INACTIVE_COUNT
        
        if [ $project_count -gt 0 ]; then
            if [ $inactive_count -gt 0 ]; then
                echo "      Found $project_count direct projects (includes $inactive_count archived)"
            else
                echo "      Found $project_count direct projects"
            fi
            
            # Store for tree structure - using simple approach
            GROUP_COUNTS_DATA="$GROUP_COUNTS_DATA$relative_path:$project_count:$inactive_count|"
            
            # Add projects with their relative path
            for project_line in "${FOUND_PROJECTS[@]}"; do
                ALL_REPOS+=("$relative_path|$project_line")
            done
        fi
    fi
    
    # Get subgroups if recursive search is enabled
    if [ "$INCLUDE_SUBGROUPS" = "true" ]; then
        if get_subgroups "$group_path"; then
            local subgroup_count=${#FOUND_SUBGROUPS[@]}
            if [ $subgroup_count -gt 0 ]; then
                echo "      Found $subgroup_count subgroups"
                
                # Store subgroups for tree structure
                GROUP_STRUCTURE_DATA="$GROUP_STRUCTURE_DATA$relative_path:${FOUND_SUBGROUPS[*]}|"
                
                # Recursively process each subgroup
                for subgroup in "${FOUND_SUBGROUPS[@]}"; do
                    # Calculate relative path for subgroup
                    local subgroup_relative_path="$relative_path"
                    if [ -n "$relative_path" ]; then
                        subgroup_relative_path="$relative_path/$(basename "$subgroup")"
                    else
                        # Remove the main group path to get relative path
                        subgroup_relative_path="${subgroup#$GROUP}"
                        subgroup_relative_path="${subgroup_relative_path#/}"
                    fi
                    
                    discover_groups_and_projects "$subgroup" "$subgroup_relative_path" $((depth + 1))
                done
            fi
        fi
    fi
}

# First pass: Discover all groups and projects with structure
echo "🔍 Discovering all repositories and group structure..."
ALL_REPOS=()

# Start discovery from the main group
discover_groups_and_projects "$GROUP" "" 0

# Function to display tree structure
display_tree_structure() {
    local base_name=$(basename "$GROUP")
    local total_inactive=0
    
    echo ""
    if [ "$TREE_VIEW_ONLY" = "true" ]; then
        echo "🌳 Repository structure for: $GROUP"
    else
        echo "📋 Expected folder structure:"
        echo "📂 $DEST/"
    fi
    echo ""
    
    # Build complete hierarchical structure
    display_group_tree "" 0
    
    # Count total inactive repositories
    for repo_data in "${ALL_REPOS[@]}"; do
        IFS='|' read -r relative_path ssh_url namespace_path archived <<< "$repo_data"
        if [ "$archived" = "true" ]; then
            total_inactive=$((total_inactive + 1))
        fi
    done
    
    if [ $total_inactive -gt 0 ]; then
        echo ""
        if [ "$TREE_VIEW_ONLY" = "true" ]; then
            echo "ℹ️  Note: Archived repositories are marked with (archived)"
        else
            echo "ℹ️  Note: Archived repositories will be cloned but may be read-only"
        fi
    fi
}

# Recursive function to display group tree structure
display_group_tree() {
    local current_path="$1"
    local depth="$2"
    
    # Create indentation based on depth
    local indent=""
    local i=0
    while [ $i -lt $depth ]; do
        indent="$indent   │"
        i=$((i + 1))
    done
    
    # Get all unique subgroups at current level
    local subgroups=()
    local found_subgroups=""
    
    # Extract subgroups from GROUP_STRUCTURE_DATA
    while IFS='|' read -r structure_entry; do
        if [ -n "$structure_entry" ]; then
            IFS=':' read -r path_key subgroup_list <<< "$structure_entry"
            if [ "$path_key" = "$current_path" ]; then
                found_subgroups="$subgroup_list"
                break
            fi
        fi
    done <<< "${GROUP_STRUCTURE_DATA//|/$'\n'}"
    
    # Convert space-separated subgroup list to array (bash compatible)
    if [ -n "$found_subgroups" ]; then
        # Use a different approach that works with older bash versions
        local temp_subgroups="$found_subgroups"
        while [ -n "$temp_subgroups" ]; do
            if echo "$temp_subgroups" | grep -q " "; then
                local first_subgroup="${temp_subgroups%% *}"
                subgroups="$subgroups$first_subgroup|"
                temp_subgroups="${temp_subgroups#* }"
            else
                subgroups="$subgroups$temp_subgroups|"
                temp_subgroups=""
            fi
        done
    fi
    
    # Get direct projects at current level
    local projects=()
    for repo_data in "${ALL_REPOS[@]}"; do
        IFS='|' read -r relative_path ssh_url namespace_path archived <<< "$repo_data"
        if [ "$relative_path" = "$current_path" ]; then
            local repo_name=$(basename "$ssh_url" .git)
            if [ "$archived" = "true" ]; then
                projects="$projects$repo_name (archived)|"
            else
                projects="$projects$repo_name|"
            fi
        fi
    done
    
    # Count subgroups and projects for this level
    local subgroup_count=0
    local project_count=0
    
    # Count subgroups
    if [ -n "$subgroups" ]; then
        local temp_count="$subgroups"
        while [ -n "$temp_count" ]; do
            if echo "$temp_count" | grep -q "|"; then
                subgroup_count=$((subgroup_count + 1))
                temp_count="${temp_count#*|}"
            else
                if [ -n "$temp_count" ]; then
                    subgroup_count=$((subgroup_count + 1))
                fi
                temp_count=""
            fi
        done
    fi
    
    # Count projects
    if [ -n "$projects" ]; then
        local temp_count="$projects"
        while [ -n "$temp_count" ]; do
            if echo "$temp_count" | grep -q "|"; then
                project_count=$((project_count + 1))
                temp_count="${temp_count#*|}"
            else
                if [ -n "$temp_count" ]; then
                    project_count=$((project_count + 1))
                fi
                temp_count=""
            fi
        done
    fi
    
    local total_items=$((subgroup_count + project_count))
    local current_item=0
    
    # Display subgroups first
    if [ -n "$subgroups" ]; then
        local temp_subgroups="$subgroups"
        while [ -n "$temp_subgroups" ]; do
            local subgroup=""
            if echo "$temp_subgroups" | grep -q "|"; then
                subgroup="${temp_subgroups%%|*}"
                temp_subgroups="${temp_subgroups#*|}"
            else
                subgroup="$temp_subgroups"
                temp_subgroups=""
            fi
            
            if [ -n "$subgroup" ]; then
                current_item=$((current_item + 1))
                local is_last=$((current_item == total_items))
                
                # Get relative path for this subgroup
                local subgroup_relative_path=""
                if [ -n "$current_path" ]; then
                    subgroup_relative_path="$current_path/$(basename "$subgroup")"
                else
                    subgroup_relative_path="${subgroup#$GROUP}"
                    subgroup_relative_path="${subgroup_relative_path#/}"
                fi
                
                # Get repo count for this subgroup
                local subgroup_repo_count=0
                local subgroup_archived_count=0
                while IFS='|' read -r count_data; do
                    if [ -n "$count_data" ]; then
                        IFS=':' read -r stored_path stored_count stored_archived <<< "$count_data"
                        if [ "$stored_path" = "$subgroup_relative_path" ]; then
                            subgroup_repo_count="$stored_count"
                            subgroup_archived_count="$stored_archived"
                            break
                        fi
                    fi
                done <<< "${GROUP_COUNTS_DATA//|/$'\n'}"
                
                # Display subgroup
                if [ $is_last -eq 1 ]; then
                    if [ $subgroup_archived_count -gt 0 ]; then
                        echo "$indent   └── 📁 $(basename "$subgroup")/ ($subgroup_repo_count repos, includes $subgroup_archived_count archived)"
                    else
                        echo "$indent   └── 📁 $(basename "$subgroup")/ ($subgroup_repo_count repos)"
                    fi
                else
                    if [ $subgroup_archived_count -gt 0 ]; then
                        echo "$indent   ├── 📁 $(basename "$subgroup")/ ($subgroup_repo_count repos, includes $subgroup_archived_count archived)"
                    else
                        echo "$indent   ├── 📁 $(basename "$subgroup")/ ($subgroup_repo_count repos)"
                    fi
                fi
                
                # Recursively display this subgroup's contents
                display_group_tree "$subgroup_relative_path" $((depth + 1))
            fi
        done
    fi
    
    # Display projects
    if [ -n "$projects" ]; then
        local temp_projects="$projects"
        while [ -n "$temp_projects" ]; do
            local project=""
            if echo "$temp_projects" | grep -q "|"; then
                project="${temp_projects%%|*}"
                temp_projects="${temp_projects#*|}"
            else
                project="$temp_projects"
                temp_projects=""
            fi
            
            if [ -n "$project" ]; then
                current_item=$((current_item + 1))
                local is_last=$((current_item == total_items))
                
                if [ $is_last -eq 1 ]; then
                    echo "$indent   └── 📄 $project"
                else
                    echo "$indent   ├── 📄 $project"
                fi
            fi
        done
    fi
}

# Display the tree structure
display_tree_structure

TOTAL_REPOS=${#ALL_REPOS[@]}
TOTAL_INACTIVE=0

# Count total inactive repositories
for repo_data in "${ALL_REPOS[@]}"; do
    IFS='|' read -r relative_path ssh_url namespace_path archived <<< "$repo_data"
    if [ "$archived" = "true" ]; then
        TOTAL_INACTIVE=$((TOTAL_INACTIVE + 1))
    fi
done

if [ $TOTAL_REPOS -eq 0 ]; then
    echo ""
    echo "❌ No repositories found in group '$GROUP'"
    if [ "$INCLUDE_SUBGROUPS" = "true" ]; then
        echo "   • No projects found in the group or its subgroups"
    else
        echo "   • No direct projects found in the group"
        echo "   • Try setting INCLUDE_SUBGROUPS=true to search subgroups"
    fi
    echo "   • Check if the group path is correct"
    echo "   • Verify your GitLab token has access to this group"
    echo "   • You can test the API directly:"
    echo "     curl -H 'PRIVATE-TOKEN: your_token' 'https://gitlab.com/api/v4/groups/$(echo $GROUP | sed 's#/#%2F#g')/projects?include_subgroups=$INCLUDE_SUBGROUPS'"
    exit 1
fi

echo ""
echo "📋 Discovery complete!"
echo "   • Found $TOTAL_REPOS repositories total"
if [ $TOTAL_INACTIVE -gt 0 ]; then
    echo "   • Including $TOTAL_INACTIVE archived repositories"
fi
if [ "$INCLUDE_SUBGROUPS" = "true" ]; then
    echo "   • Searched group and all subgroups"
else
    echo "   • Searched direct group projects only"
fi
echo ""

# Exit early if tree view only mode is enabled
if [ "$TREE_VIEW_ONLY" = "true" ]; then
    echo "🌳 Tree view complete! Structure displayed above."
    echo "📊 Summary:"
    echo "   • Total repositories found: $TOTAL_REPOS"
    if [ $TOTAL_INACTIVE -gt 0 ]; then
        echo "   • Including $TOTAL_INACTIVE archived repositories"
    fi
    if [ "$INCLUDE_SUBGROUPS" = "true" ]; then
        echo "   • Searched group and all subgroups"
    else
        echo "   • Searched direct group projects only"
    fi
    echo "   • Mode: Tree view only (no downloads)"
    echo ""
    echo "✅ Repository structure analysis complete!"
    exit 0
fi

# =============================================================================
# REPOSITORY CLONING
# =============================================================================

# Initialize cloning variables
CURRENT_REPO=0
TOTAL_CLONED=0
TOTAL_SKIPPED=0
TOTAL_SKIPPED_ARCHIVED=0

echo "🚀 Starting repository cloning process..."
echo ""

# Process each repository
for repo_data in "${ALL_REPOS[@]}"; do
    CURRENT_REPO=$((CURRENT_REPO + 1))
    
    # Parse the repo data (format: "relative_path|ssh_url|namespace_path|archived")
    IFS='|' read -r relative_path ssh_url namespace_path archived <<< "$repo_data"
    
    # Skip archived repositories if flag is set
    if [ "$SKIP_ARCHIVED" = "true" ] && [ "$archived" = "true" ]; then
        echo "📦 [$CURRENT_REPO/$TOTAL_REPOS] Skipping archived: $(basename "$ssh_url" .git)"
        echo "   🗃️  Repository is archived and SKIP_ARCHIVED=true"
        echo ""
        TOTAL_SKIPPED_ARCHIVED=$((TOTAL_SKIPPED_ARCHIVED + 1))
        continue
    fi
    
    # Extract repository name from SSH URL
    NAME=$(basename "$ssh_url" .git)
    
    # Determine target directory
    if [ "$MAINTAIN_STRUCTURE" = "true" ] && [ -n "$relative_path" ]; then
        target_dir="$relative_path"
        target_path="$target_dir/$NAME"
    else
        target_dir=""
        target_path="$NAME"
    fi
    
    echo "📦 [$CURRENT_REPO/$TOTAL_REPOS] Processing: $NAME"
    if [ -n "$target_dir" ]; then
        echo "   📁 Target: $target_path"
    fi
    if [ "$archived" = "true" ]; then
        echo "   🗃️  Note: This is an archived repository"
    fi
    
    # Create target directory if needed
    if [ -n "$target_dir" ] && [ ! -d "$target_dir" ]; then
        echo "   📁 Creating directory: $target_dir"
        mkdir -p "$target_dir"
    fi
    
    if [ -d "$target_path" ]; then
        echo "   ⚠️  Skipping (directory already exists)"
        TOTAL_SKIPPED=$((TOTAL_SKIPPED + 1))
    else
        echo "   ⬇️  Cloning..."
        
        # Clone with submodules to the target path
        if [ -n "$target_dir" ]; then
            # Clone into subdirectory
            if git clone --recurse-submodules --progress "$ssh_url" "$target_path" 2>/dev/null; then
                echo "   ✅ Successfully cloned to $target_path"
                TOTAL_CLONED=$((TOTAL_CLONED + 1))
            else
                echo "   ❌ Failed to clone"
            fi
        else
            # Clone into current directory
            if git clone --recurse-submodules --progress "$ssh_url" 2>/dev/null; then
                echo "   ✅ Successfully cloned"
                TOTAL_CLONED=$((TOTAL_CLONED + 1))
            else
                echo "   ❌ Failed to clone"
            fi
        fi
    fi
    echo ""
done

# =============================================================================
# COMPLETION SUMMARY
# =============================================================================

echo "🎉 Repository cloning completed!"
echo "📊 Summary:"
echo "   • Total repositories found: $TOTAL_REPOS"
echo "   • Successfully cloned: $TOTAL_CLONED repositories"
echo "   • Skipped (already exist): $TOTAL_SKIPPED repositories"
if [ "$SKIP_ARCHIVED" = "true" ] && [ $TOTAL_SKIPPED_ARCHIVED -gt 0 ]; then
    echo "   • Skipped (archived): $TOTAL_SKIPPED_ARCHIVED repositories"
    echo "   • Total processed: $((TOTAL_CLONED + TOTAL_SKIPPED)) repositories"
else
    echo "   • Total processed: $((TOTAL_CLONED + TOTAL_SKIPPED + TOTAL_SKIPPED_ARCHIVED)) repositories"
fi
if [ "$MAINTAIN_STRUCTURE" = "true" ]; then
    echo "   • Structure: GitLab folder hierarchy maintained"
else
    echo "   • Structure: All repos in root directory"
fi
echo "   • Destination: $(pwd)"
echo ""
echo "✅ All repositories from subgroup '$GROUP' have been processed!"

# =============================================================================
# END OF SCRIPT
# =============================================================================
