<!doctype html><html><head><title>{{ $page_title }}</title></head><body>
<h1>{{ $page_title }}</h1><table>
@foreach ($items as $item)
<tr><td>{{ $item->id }}</td><td>{{ $item->name }}</td><td>{{ $item->price }}</td></tr>
@endforeach
</table></body></html>
