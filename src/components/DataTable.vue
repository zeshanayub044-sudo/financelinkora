<script setup lang="ts">
defineProps<{ rows: Record<string, unknown>[]; columns: string[][] }>();
</script>
<template>
 <div class="table-wrap"><table><thead><tr><th v-for="c in columns" :key="c[0]">{{ c[1] }}</th></tr></thead>
 <tbody><tr v-for="(row,i) in rows" :key="String(row.id ?? i)"><td v-for="c in columns" :key="c[0]">{{ row[c[0]] ?? "—" }}</td></tr></tbody></table></div>
</template>
