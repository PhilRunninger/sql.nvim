"  vim: foldmethod=marker

let s:stateFilePath = stdpath('data') . '\sql.nvim\userstate.json'
let s:sessionConnections = {}

function! sql#state#read() abort   "{{{1
    if !filereadable(s:stateFilePath)
        return {"version":3, "connections":{}, "marks":{}}
    endif

    " Load the user state file and migrate to the lastest version.

    let state = json_decode(readfile(s:stateFilePath))
    " Version 1
    "
    "   [
    "     {'file':path, 'plt':platform, 'srv':server, 'db':database, 'accessed':1234567890},...
    "   ]
    "
    if type(state) == v:t_list

        " Convert to Version 2
        "
        "   [
        "     {'file':path, 'plt':platform, 'srv':server, 'db':database, 'date':'2026-05-08T23:26:53'},...
        "   ]
        "
        for conn in state
            if has_key(conn, 'accessed')
                let conn['date'] = conn.accessed
                call remove(conn, 'accessed')
            endif

            if type(conn.date) == v:t_number
                let conn.date = strftime('%Y-%m-%dT%H:%M:%S', conn.date)
            endif
        endfor

        " Convert to Version 3
        "
        "   {
        "     'version':3,
        "     'connections':{path1:{'db':[platform, server, database], 'date':date},...},
        "     'marks':{mark1:[platform, server, database],...}
        "   }
        "
        let temp = {}
        for conn in state
            let temp[conn.file] = {'db': [conn.plt, conn.srv, conn.db], 'date': conn.date}
        endfor
        let state = { 'version': 3, 'connections': temp, 'marks': {} }

    endif

    return state
endfunction

function! s:bufnr2filename(bufnr) abort   " {{{1
    let bufname = bufname(str2nr(a:bufnr))
    return empty(bufname) ? printf('(((No Name-%d)))', a:bufnr) : fnamemodify(bufname, ':p')
endfunction

function! sql#state#getConnection(bufnr) abort   " {{{1
    if has_key(s:sessionConnections, a:bufnr)
        return s:sessionConnections[a:bufnr]
    endif

    let state = sql#state#read()
    let filename = s:bufnr2filename(a:bufnr)
    if has_key(state.connections, filename)
        return state.connections[filename].db
    endif

    return []
endfunction

function! sql#state#saveAs(abuf, afile) abort   " {{{1
    " This function is specifically designed to handle saving a
    " &buftype=nofile buffer when using the `:w filename` command. That's the
    " only way to save such a buffer. It just so happens to work when saving
    " normal SQL buffers too. <abuf> refers to the original buffer, and
    " <afile> is the new filename.
    let db = sql#state#getConnection(a:abuf)
    call s:write(a:buf, fnamemodify(a:afile, ':p'), db)
endfunction

function! sql#state#setConnection(bufnr, db) abort   " {{{1
    let s:sessionConnections[a:bufnr] = a:db
    call s:write(a:bufnr, s:bufnr2filename(a:bufnr), a:db)
endfunction

function! sql#state#getMarks() abort   " {{{1
    return sql#state#read().marks
endfunction

function! sql#state#deleteMark(mark) abort   " {{{1
    let state = sql#state#read()
    if has_key(state.marks, a:mark)
        call remove(state.marks, a:mark)
    endif
    call sql#state#write(state)
endfunction

function! sql#state#saveMark(mark, db) abort   " {{{1
    let state = sql#state#read()
    let state.marks[a:mark] = a:db
    call sql#state#write(state)
endfunction

function! s:write(bufnr, filename, db) abort   " {{{1
    " Don't save connections for 'nofile' buffers.
    if  getbufvar(a:bufnr, '&buftype') == 'nofile'
        return
    endif
    " Don't save connections for unsaved buffers.
    if a:filename =~? '(((No Name-\d\+)))'
        return
    endif

    let state = sql#state#read()
    let state.connections[a:filename] = {'db': a:db, 'date': strftime('%Y-%m-%dT%H:%M:%S')}

    call sql#state#write(state)
endfunction

function! sql#state#write(state = {})   " {{{1
    let state = empty(a:state) ? sql#state#read() : a:state

    " Update the last access date for all open buffers
    for bufnr in keys(s:sessionConnections)
        let filename = s:bufnr2filename(bufnr)
        if has_key(state.connections, filename)
            let state.connections[filename].date = strftime('%Y-%m-%dT%H:%M:%S')
        endif
    endfor

    " Save only the 500 most recent connections.
    let sortedConnections = sort(items(state.connections), {a,b -> a[1].date < b[1].date ? 1 : -1})
    if len(sortedConnections) > 500
        for oldConnection in remove(sortedConnections, 500, -1)
            call remove(state.connections, oldConnection[0])
        endfor
    endif

    call writefile([json_encode(state)], s:stateFilePath)
endfunction
