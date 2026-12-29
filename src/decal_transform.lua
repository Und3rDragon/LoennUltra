local transform = {}

local pi = math.pi
local rotationDeadZone = 8

-- Base visual sizes in logical pixels.
-- Scale visuals by clamp(camera zoom / 2, 0.1, 1).
-- Keep stroke widths and minimum pointer targets independent of camera zoom.
local minScale, maxScale = 0.1, 1
local resizeSize, rotationRadius = 8, 6
local handleGap, rotationOffset = 4, 24
local minResizeHit, minRotationHit = 6, 9
local fields = {"x", "y", "scaleX", "scaleY", "rotation"}

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function transform.read(item)
    local pose = {}
    for _, key in ipairs(fields) do
        pose[key] = item[key]
    end
    return pose
end

function transform.equal(a, b)
    for _, key in ipairs(fields) do
        if a[key] ~= b[key] then
            return false
        end
    end
    return true
end

-- Legacy move and quarter-turn commands can round on inverse arithmetic.
-- Accept that roundoff when locating a replay target and still restore exact fields.
function transform.equivalent(a, b)
    for _, key in ipairs(fields) do
        local left, right = a[key], b[key]
        if key == "rotation" then
            left, right = left or 0, right or 0
        elseif key == "scaleX" or key == "scaleY" then
            left, right = left or 1, right or 1
        end

        if left ~= right then
            if not finite(left) or not finite(right) then
                return false
            end
            local delta = key == "rotation" and ((left - right + 180) % 360 - 180) or left - right
            if math.abs(delta) > 1e-9 then
                return false
            end
        end
    end
    return true
end

function transform.apply(item, pose)
    for _, key in ipairs(fields) do
        item[key] = pose[key]
    end
end

local function project(room, viewport, x, y)
    return (room.x + x) * viewport.scale + math.floor(-viewport.x),
           (room.y + y) * viewport.scale + math.floor(-viewport.y)
end

local function unproject(room, viewport, x, y)
    return (x - math.floor(-viewport.x)) / viewport.scale - room.x,
           (y - math.floor(-viewport.y)) / viewport.scale - room.y
end

local function rotate(x, y, c, s)
    return x * c - y * s, x * s + y * c
end

local function point(frame, pose, ix, iy)
    local x, y = rotate((frame.cx + ix * frame.hw) * (pose.scaleX or 1),
        (frame.cy + iy * frame.hh) * (pose.scaleY or 1), frame.c, frame.s)
    return pose.x + x, pose.y + y
end

function transform.frame(drawable, pose)
    if not drawable or not drawable.quad or not finite(pose.x) or not finite(pose.y)
        or not finite(pose.scaleX or 1) or not finite(pose.scaleY or 1)
        or not finite(pose.rotation or 0) then
        return
    end

    local _, _, width, height = drawable.quad:getViewport()
    local ox, oy = drawable:getDrawOrigin()
    if not finite(width) or not finite(height) or not finite(ox) or not finite(oy)
        or width <= 0 or height <= 0 then
        return
    end

    local radians = math.rad((pose.rotation or 0) % 360)
    return {
        hw = width / 2, hh = height / 2,
        cx = width / 2 - ox, cy = height / 2 - oy,
        c = math.cos(radians), s = math.sin(radians)
    }
end

-- Use a world-aligned frame for a new group. Bounds come from the rendered
-- quads, including trim offsets. Scale limits apply to the shared factors.
function transform.groupFrame(members)
    local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
    local frame = {cx = 0, cy = 0, c = 1, s = 0, minX = 0, minY = 0, maxX = math.huge, maxY = math.huge}
    for _, member in ipairs(members) do
        local pose, f = member.before, member.frame
        local sx, sy = math.abs(pose.scaleX or 1), math.abs(pose.scaleY or 1)
        local x, y = point(f, pose, 0, 0)
        local w = math.abs(f.c) * sx * f.hw + math.abs(f.s) * sy * f.hh
        local h = math.abs(f.s) * sx * f.hw + math.abs(f.c) * sy * f.hh
        left, top = math.min(left, x - w), math.min(top, y - h)
        right, bottom = math.max(right, x + w), math.max(bottom, y + h)

        local angle = pose.rotation or 0
        if angle % 90 ~= 0 then
            frame.uniform = true
        elseif angle % 180 == 90 then
            sx, sy = sy, sx
        end
        -- A collapsed local axis stays collapsed under a group transform.
        if sx > 0 then
            frame.minX, frame.maxX = math.max(frame.minX, 0.01 / sx), math.min(frame.maxX, 16 / sx)
        end
        if sy > 0 then
            frame.minY, frame.maxY = math.max(frame.minY, 0.01 / sy), math.min(frame.maxY, 16 / sy)
        end
    end
    frame.hw, frame.hh = (right - left) / 2, (bottom - top) / 2
    if not finite(frame.hw) or not finite(frame.hh) or frame.hw < 1e-8 or frame.hh < 1e-8 then
        return
    end
    return frame, {x = left + frame.hw, y = top + frame.hh, scaleX = 1, scaleY = 1, rotation = 0}
end

-- Transform pivots and local axes from the press-time poses, never the last preview.
function transform.updateGroup(members, drag, pose)
    local start = drag.before
    local c, s = math.cos(math.rad(pose.rotation)), math.sin(math.rad(pose.rotation))
    for _, member in ipairs(members) do
        local before, after = member.before, member.after
        transform.apply(after, before)
        if pose ~= start then
            if drag.rotation then
                local x, y = rotate(before.x - start.x, before.y - start.y, c, s)
                after.x, after.y = start.x + x, start.y + y
                after.rotation = ((before.rotation or 0) + pose.rotation) % 360
            else
                local sx, sy = pose.scaleX, pose.scaleY
                local angle = before.rotation or 0
                if sx ~= 1 then
                    after.x = drag.ax + (before.x - drag.ax) * sx
                end
                if sy ~= 1 then
                    after.y = drag.ay + (before.y - drag.ay) * sy
                end
                if angle % 180 == 90 then
                    sx, sy = sy, sx
                elseif angle % 90 ~= 0 and sx * sy < 0 then
                    -- A single world reflection reverses the local rotation.
                    after.rotation = (-angle) % 360
                end
                if sx ~= 1 then
                    after.scaleX = (before.scaleX or 1) * sx
                end
                if sy ~= 1 then
                    after.scaleY = (before.scaleY or 1) * sy
                end
            end
        end
    end
end

local handleDirections = {
    {-1, -1}, {0, -1}, {1, -1}, {1, 0},
    {1, 1}, {0, 1}, {-1, 1}, {-1, 0}
}

local function screenPoint(frame, pose, room, viewport, ix, iy)
    return project(room, viewport, point(frame, pose, ix, iy))
end

local function sign(value)
    return value < 0 and -1 or 1
end

function transform.layout(frame, pose, room, viewport, reuse)
    local layout = reuse or {handles = {}, outline = {}}
    local handles, outline = layout.handles, layout.outline
    local width = frame.hw * math.abs(pose.scaleX or 1) * viewport.scale
    local height = frame.hh * math.abs(pose.scaleY or 1) * viewport.scale
    local scale = math.max(minScale, math.min(maxScale, viewport.scale / 2.0))
    layout.size = resizeSize * scale
    layout.radius = rotationRadius * scale
    layout.gap = handleGap * scale
    layout.resizeHit = math.max(minResizeHit, layout.size / 2 + 2)
    layout.rotationHit = math.max(minRotationHit, layout.radius + 3)

    -- Leave clearance even when adjacent axis-aligned squares lie on a diagonal.
    local spacing = layout.size * 1.5
    local compact = width < spacing or height < spacing
    local separation = spacing + scale
    local centerX, centerY = screenPoint(frame, pose, room, viewport, 0, 0)
    local sx, sy = sign(pose.scaleX or 1), sign(pose.scaleY or 1)

    for index, direction in ipairs(handleDirections) do
        local ix, iy = unpack(direction)
        local x, y = screenPoint(frame, pose, room, viewport, ix, iy)
        if ix ~= 0 and iy ~= 0 then
            outline[index], outline[index + 1] = x, y
        end

        local dx, dy = rotate(ix * sx, iy * sy, frame.c, frame.s)
        local displayX, displayY = x, y
        if compact then
            local px, py = rotate(ix * sx * math.max(width, separation), iy * sy * math.max(height, separation), frame.c, frame.s)
            displayX, displayY = centerX + px, centerY + py
        end
        local handle = handles[index] or {ix = ix, iy = iy}
        handle.x, handle.y, handle.edgeX, handle.edgeY = displayX, displayY, x, y
        handle.dx, handle.dy = dx, dy
        handles[index] = handle
    end

    -- Pick the same visual side for mirrored decals. The knob rotates with the outline.
    local top = handles[sy > 0 and 2 or 6]
    local rx, ry = rotate(0, -rotationOffset * scale, frame.c, frame.s)
    local knob = handles[9] or {rotation = true}
    knob.x, knob.y = top.x + rx, top.y + ry
    knob.edgeX, knob.edgeY = top.edgeX, top.edgeY
    layout.top = top
    handles[9] = knob
    layout.hasArea = width > 0 and height > 0
    return layout
end

function transform.hit(layout, x, y)
    local nearest, distance
    local hitRadius, rotationHit = layout.resizeHit, layout.rotationHit
    for index, handle in ipairs(layout.handles) do
        local dx, dy = x - handle.x, y - handle.y
        local squared = dx * dx + dy * dy
        local inside = handle.rotation and squared <= rotationHit * rotationHit
            or not handle.rotation and math.abs(dx) <= hitRadius and math.abs(dy) <= hitRadius
        if inside and (not distance or squared < distance) then
            nearest, distance = index, squared
        end
    end
    if nearest then
        return nearest, distance, true
    end

    -- Existing users can still grab anywhere on an edge, including between handles.
    for index = 2, 8, 2 do
        local first = layout.handles[index - 1]
        local last = layout.handles[index % 8 + 1]
        local dx, dy = last.edgeX - first.edgeX, last.edgeY - first.edgeY
        local length = dx * dx + dy * dy
        if length > 0 then
            local ratio = ((x - first.edgeX) * dx + (y - first.edgeY) * dy) / length
            local ex, ey = x - first.edgeX - ratio * dx, y - first.edgeY - ratio * dy
            local squared = ex * ex + ey * ey
            if ratio >= 0 and ratio <= 1 and squared <= 16 and (not distance or squared < distance) then
                nearest, distance = index, squared
            end
        end
    end
    return nearest, distance, false
end

local function pointerAngle(pose, room, viewport, x, y)
    local px, py = project(room, viewport, pose.x, pose.y)
    local dx, dy = x - px, y - py
    if dx * dx + dy * dy >= rotationDeadZone * rotationDeadZone then
        return math.atan2(dy, dx)
    end
end

function transform.begin(frame, pose, handle, room, viewport, x, y)
    local px, py = unproject(room, viewport, x, y)
    local drag = {frame = frame, before = pose, startX = px, startY = py, angle = 0, rotation = handle.rotation}
    if handle.rotation then
        drag.pointerAngle = pointerAngle(pose, room, viewport, x, y)
    else
        drag.ix, drag.iy = handle.ix, handle.iy
        drag.ax, drag.ay = point(frame, pose, -handle.ix, -handle.iy)
    end
    return drag
end

-- All Layers uses texture-local handle indices, even for mirrored members.
-- Intersect scale limits before snapping the driver, never round the followers.
function transform.beginIndependent(drag, members)
    if drag.rotation then
        return
    end
    local minX, minY, maxX, maxY = 0, 0, math.huge, math.huge
    for _, member in ipairs(members) do
        local before = member.before
        local sx, sy = math.abs(before.scaleX or 1), math.abs(before.scaleY or 1)
        if drag.ix ~= 0 and (sx < 0.01 or sx > 16) or drag.iy ~= 0 and (sy < 0.01 or sy > 16) then
            drag.blocked = true
            return
        end
        if drag.ix ~= 0 then
            minX, maxX = math.max(minX, 0.01 / sx), math.min(maxX, 16 / sx)
        end
        if drag.iy ~= 0 then
            minY, maxY = math.max(minY, 0.01 / sy), math.min(maxY, 16 / sy)
        end
    end
    local dx, dy = math.abs(drag.before.scaleX or 1), math.abs(drag.before.scaleY or 1)
    if drag.ix ~= 0 then
        drag.minX, drag.maxX = minX * dx, maxX * dx
    end
    if drag.iy ~= 0 then
        drag.minY, drag.maxY = minY * dy, maxY * dy
    end
    drag.minimum, drag.maximum = math.max(minX, minY), math.min(maxX, maxY)
end

function transform.updateIndependent(members, drag, pose)
    local start = drag.before
    local angle = (pose.rotation or 0) - (start.rotation or 0)
    local fx, fy = 1, 1
    if not drag.rotation and pose ~= start then
        if drag.ix ~= 0 then
            fx = (pose.scaleX or 1) / (start.scaleX or 1)
        end
        if drag.iy ~= 0 then
            fy = (pose.scaleY or 1) / (start.scaleY or 1)
        end
    end
    for _, member in ipairs(members) do
        local before, after, frame = member.before, member.after, member.frame
        transform.apply(after, before)
        if before == start then
            transform.apply(after, pose)
        elseif drag.rotation and angle ~= 0 then
            after.rotation = ((before.rotation or 0) + angle) % 360
        elseif fx ~= 1 or fy ~= 1 then
            local sx, sy = before.scaleX or 1, before.scaleY or 1
            if fx ~= 1 then
                after.scaleX = sx * fx
            end
            if fy ~= 1 then
                after.scaleY = sy * fy
            end
            -- Subtract the change in each opposite handle's local offset.
            local dx, dy = rotate((frame.cx - drag.ix * frame.hw) * (sx - (after.scaleX or 1)),
                (frame.cy - drag.iy * frame.hh) * (sy - (after.scaleY or 1)), frame.c, frame.s)
            after.x, after.y = before.x + dx, before.y + dy
        end
    end
end

local function snap(value, step)
    return math.floor(value / step + 0.5) * step
end

local function resizeSign(scale, direction, distance, deadBand)
    return math.abs(distance) > deadBand and sign(distance * direction) or sign(scale)
end

local function resizeAxis(initial, direction, size, delta, step, deadBand, minimum, maximum)
    if direction == 0 then
        return initial
    end

    local scale = initial or 1
    local extent = scale * size * direction
    local snapped = snap(delta, step)
    local side = resizeSign(scale, direction, extent + delta, deadBand)

    if snapped == 0 and side == sign(scale) then
        return initial
    end

    local candidate = (extent + snapped) / (size * direction)
    return side * math.max(minimum or 0.01, math.min(maximum or 16, side * candidate))
end

local function proportionalResize(drag, dx, dy, step, deadBand)
    local before = drag.before
    local sx, sy = before.scaleX or 1, before.scaleY or 1
    local w, h = drag.frame.hw * 2 * sx * drag.ix, drag.frame.hh * 2 * sy * drag.iy
    local width, height = math.abs(w), math.abs(h)
    if math.min(width, height) < 1e-8 then
        return before.scaleX, before.scaleY
    end

    -- Project onto the starting diagonal in the pointer's quadrant. Snap only
    -- the longer dimension's change, then clamp the shared factor for both axes.
    local x, y = w + dx, h + dy
    local factor = (math.abs(x) * width + math.abs(y) * height) / (width * width + height * height)
    local length = math.max(width, height)
    local change = snap((factor - 1) * length, step)
    local sideX = resizeSign(sx, drag.ix, x, deadBand)
    local sideY = resizeSign(sy, drag.iy, y, deadBand)
    local minimum = 0.01 / math.min(math.abs(sx), math.abs(sy))
    local maximum = 16 / math.max(math.abs(sx), math.abs(sy))
    if drag.minimum then
        minimum, maximum = drag.minimum, drag.maximum
    elseif drag.frame.minX then
        minimum = math.max(drag.frame.minX, drag.frame.minY)
        maximum = math.min(drag.frame.maxX, drag.frame.maxY)
    end
    if minimum > maximum or not finite(change)
        or (change == 0 and sideX == sign(sx) and sideY == sign(sy)) then
        return before.scaleX, before.scaleY
    end

    factor = math.max(minimum, math.min(maximum, 1 + change / length))
    return sideX * math.abs(sx) * factor, sideY * math.abs(sy) * factor
end

function transform.update(drag, room, viewport, x, y, precise, proportional)
    local frame, before = drag.frame, drag.before
    if drag.rotation then
        local current = pointerAngle(before, room, viewport, x, y)
        if current and drag.pointerAngle then
            drag.angle = drag.angle + (current - drag.pointerAngle + pi) % (2 * pi) - pi
        end
        drag.pointerAngle = current

        local delta = math.deg(drag.angle)
        local start = before.rotation or 0
        if precise then
            drag.cardinal = nil
        elseif math.abs(delta) > 1e-8 or drag.cardinal then
            -- Keep the unwrapped pointer integral untouched by either snap mode.
            local angle = start + delta
            local nearest = snap(angle, 90)
            local threshold = drag.cardinal == nearest and 8 or 5
            drag.cardinal = math.abs(angle - nearest) <= threshold + 1e-9 and nearest or nil
            if drag.cardinal then
                delta = drag.cardinal - start
            end
        end
        if math.abs((delta + 180) % 360 - 180) < 1e-8 then
            return before
        end

        local pose = transform.read(before)
        pose.rotation = (start + delta) % 360
        return pose
    end

    local px, py = unproject(room, viewport, x, y)
    local dx, dy = rotate(px - drag.startX, py - drag.startY, frame.c, -frame.s)
    local step = precise and 1 or 8
    local deadBand = 1 / viewport.scale
    local sx, sy
    if drag.blocked or frame.minX and (frame.minX > 1 or frame.minY > 1 or frame.maxX < 1 or frame.maxY < 1) then
        return before
    end
    if (proportional or frame.uniform) and drag.ix ~= 0 and drag.iy ~= 0 then
        sx, sy = proportionalResize(drag, dx, dy, step, deadBand)
    elseif frame.uniform then
        -- Stretching just one world axis would shear oblique artwork. Scale
        -- about the opposite midpoint, reflecting only the crossed axis.
        local horizontal = drag.ix ~= 0
        local factor = resizeAxis(1, horizontal and drag.ix or drag.iy,
            horizontal and frame.hw * 2 or frame.hh * 2, horizontal and dx or dy, step, deadBand,
            math.max(frame.minX, frame.minY), math.min(frame.maxX, frame.maxY))
        sx, sy = horizontal and factor or math.abs(factor), horizontal and math.abs(factor) or factor
    else
        sx = resizeAxis(before.scaleX, drag.ix, frame.hw * 2, dx, step, deadBand,
            drag.minX or frame.minX, drag.maxX or frame.maxX)
        sy = resizeAxis(before.scaleY, drag.iy, frame.hh * 2, dy, step, deadBand,
            drag.minY or frame.minY, drag.maxY or frame.maxY)
    end
    if sx == before.scaleX and sy == before.scaleY then
        return before
    end

    local pose = transform.read(before)
    pose.scaleX, pose.scaleY = sx, sy
    local ox, oy = point(frame, {x = 0, y = 0, scaleX = sx, scaleY = sy}, -drag.ix, -drag.iy)
    pose.x, pose.y = drag.ax - ox, drag.ay - oy
    return pose
end

local function squareHandleTrim(dx, dy, handleSize, gap)
    local length = math.sqrt(dx * dx + dy * dy)

    if length == 0 then
        return handleSize / 2 + gap
    end

    return (handleSize / 2) * length
        / math.max(math.abs(dx), math.abs(dy)) + gap
end

local function drawTrimmedLine(x1, y1, x2, y2, trimStart, trimEnd)
    local dx, dy = x2 - x1, y2 - y1
    local length = math.sqrt(dx * dx + dy * dy)

    if length <= trimStart + trimEnd then
        return
    end

    local ux, uy = dx / length, dy / length

    love.graphics.line(
        x1 + ux * trimStart,
        y1 + uy * trimStart,
        x2 - ux * trimEnd,
        y2 - uy * trimEnd
    )
end

-- Highlight the actual members, leaving empty space inside the group clear.
function transform.drawGroupFill(members, room, viewport, fill)
    if fill[4] <= 0 then
        return
    end
    love.graphics.setColor(fill)
    for _, member in ipairs(members) do
        local pose, frame = member.after or member.before, member.frame
        local sx, sy = pose.scaleX or 1, pose.scaleY or 1
        if sx ~= 0 and sy ~= 0 then
            local x, y = project(room, viewport, pose.x, pose.y)
            love.graphics.push()
            love.graphics.translate(x, y)
            love.graphics.rotate(member.drawable.rotation)
            love.graphics.scale(sx * viewport.scale, sy * viewport.scale)
            love.graphics.rectangle("fill", frame.cx - frame.hw, frame.cy - frame.hh, 2 * frame.hw, 2 * frame.hh)
            love.graphics.pop()
        end
    end
end

function transform.draw(layout, border, fill, hover, handleFill, dragging)
    local outline = layout.outline
    love.graphics.setLineWidth(1)

    if layout.hasArea and fill and fill[4] > 0 then
        love.graphics.setColor(fill)
        love.graphics.polygon("fill", outline)
    end

    love.graphics.setColor(border)

    local size, radius, gap = layout.size, layout.radius, layout.gap

    for i = 1, #outline, 2 do
        local j = i + 2
        if j > #outline then
            j = 1
        end

        local x1, y1 = outline[i], outline[i + 1]
        local x2, y2 = outline[j], outline[j + 1]
        local mx, my = (x1 + x2) / 2, (y1 + y2) / 2

        local edgeTrim = squareHandleTrim(
            x2 - x1, y2 - y1, size, gap
        )

        drawTrimmedLine(x1, y1, mx, my, edgeTrim, edgeTrim)
        drawTrimmedLine(mx, my, x2, y2, edgeTrim, edgeTrim)
    end

    local top, knob = layout.top, layout.handles[9]
    drawTrimmedLine(top.x, top.y, knob.x, knob.y,
        squareHandleTrim(knob.x - top.x, knob.y - top.y, size, gap),
        radius + gap)

    local function drawHandle(handle)
        local x, y = handle.x, handle.y
        local half = size / 2
        if handleFill and handleFill[4] > 0 then
            love.graphics.setColor(handleFill)
            if handle.rotation then
                love.graphics.circle("fill", x, y, radius)
            else
                love.graphics.rectangle("fill", x - half, y - half, size, size)
            end
            love.graphics.setColor(border)
        end

        if handle.rotation then
            love.graphics.circle("line", x, y, radius)
        else
            love.graphics.rectangle("line", x - half, y - half, size, size)
        end
    end

    for index, handle in ipairs(layout.handles) do
        if index ~= hover then
            drawHandle(handle)
        end
    end
    if hover then
        -- Keep the configured interior visible in every interaction state.
        love.graphics.setLineWidth(dragging and 3 or 2)
        drawHandle(layout.handles[hover])
        love.graphics.setLineWidth(1)
    end
end

return transform
